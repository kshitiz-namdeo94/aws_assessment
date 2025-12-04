#############################
# main.tf — ALB + ASG across AZs (private EC2)
# Usage: pass vpc_id, public_subnet_ids (list), private_subnet_ids (list)
# Ensure private subnets have outbound (NAT) for user-data package installs
#############################

terraform {
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }
  required_version = ">= 1.3.0"
}

provider "aws" {
  region = var.aws_region
}

#####################
# Variables - edit / pass via -var
#####################
variable "prefix" {
  type    = string
  default = "Kshitiz_Namdeo"
}

variable "aws_region" {
  type    = string
  default = "us-east-1"
}

variable "vpc_id" {
  description = "VPC id where resources will be created"
  type        = string
}

variable "public_subnet_ids" {
  description = "List of public subnet ids (for ALB) - must be in at least 2 AZs"
  type        = list(string)
}

variable "private_subnet_ids" {
  description = "List of private subnet ids for ASG (at least 2 subnets in different AZs)"
  type        = list(string)
}

variable "instance_type" {
  type    = string
  default = "t2.micro"
}

variable "min_size" {
  type    = number
  default = 2
}

variable "max_size" {
  type    = number
  default = 3
}

variable "desired_capacity" {
  type    = number
  default = 2
}

#####################
# IAM role for EC2 to use SSM (recommended)
#####################
data "aws_iam_policy_document" "assume_role" {
  statement {
    effect = "Allow"
    principals {
      type        = "Service"
      identifiers = ["ec2.amazonaws.com"]
    }
    actions = ["sts:AssumeRole"]
  }
}

resource "aws_iam_role" "ec2_ssm_role" {
  name               = "${var.prefix}_ec2_ssm_role"
  assume_role_policy = data.aws_iam_policy_document.assume_role.json
  tags = { Name = "${var.prefix}_ec2_ssm_role" }
}

resource "aws_iam_role_policy_attachment" "ssm_attach" {
  role       = aws_iam_role.ec2_ssm_role.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

resource "aws_iam_instance_profile" "ec2_profile" {
  name = "${var.prefix}_ec2_instance_profile"
  role = aws_iam_role.ec2_ssm_role.name
}

#####################
# Security Groups
#####################
# ALB security group - allow HTTP from internet
resource "aws_security_group" "alb_sg" {
  name        = "${var.prefix}_alb_sg"
  description = "ALB SG - allow HTTP"
  vpc_id      = var.vpc_id

  ingress {
    description      = "HTTP from anywhere"
    from_port        = 80
    to_port          = 80
    protocol         = "tcp"
    cidr_blocks      = ["0.0.0.0/0"]
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = { Name = "${var.prefix}_alb_sg" }
}

# EC2 security group - allow traffic only from ALB SG
resource "aws_security_group" "ec2_sg" {
  name        = "${var.prefix}_ec2_sg"
  description = "EC2 SG - allow HTTP from ALB"
  vpc_id      = var.vpc_id

  ingress {
    description       = "HTTP from ALB"
    from_port         = 80
    to_port           = 80
    protocol          = "tcp"
    security_groups   = [aws_security_group.alb_sg.id]
  }

  # Optional: allow SSH from your IP if you need to debug
  ingress {
    description = "SSH from anywhere (remove or restrict in prod)"
    from_port   = 22
    to_port     = 22
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = { Name = "${var.prefix}_ec2_sg" }
}

#####################
# ALB - internet facing
#####################
resource "aws_lb" "alb" {
  name               = "${var.prefix}-alb"
  internal           = false
  load_balancer_type = "application"
  security_groups    = [aws_security_group.alb_sg.id]
  subnets            = var.public_subnet_ids

  tags = { Name = "${var.prefix}-alb" }
}

# Target group for HTTP on port 80
resource "aws_lb_target_group" "tg" {
  name        = "${var.prefix}-tg"
  port        = 80
  protocol    = "HTTP"
  target_type = "instance"
  vpc_id      = var.vpc_id
  health_check {
    path                = "/"
    port                = "80"
    protocol            = "HTTP"
    healthy_threshold   = 2
    unhealthy_threshold = 2
    interval            = 30
    timeout             = 5
  }
  tags = { Name = "${var.prefix}-tg" }
}

# Listener: ALB port 80 -> target group
resource "aws_lb_listener" "http" {
  load_balancer_arn = aws_lb.alb.arn
  port              = "80"
  protocol          = "HTTP"

  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.tg.arn
  }
}

#####################
# Launch Template for ASG instances
# user-data installs nginx and writes simple index
#####################
data "aws_ami" "amazon_linux" {
  most_recent = true
  owners      = ["137112412989"]
  filter {
    name   = "name"
    values = ["amzn2-ami-hvm-*-x86_64-gp2"]
  }
}

resource "aws_launch_template" "web_lt" {
  name_prefix   = "${var.prefix}-lt-"
  image_id      = data.aws_ami.amazon_linux.id
  instance_type = var.instance_type
  iam_instance_profile {
    name = aws_iam_instance_profile.ec2_profile.name
  }
  network_interfaces {
    security_groups = [aws_security_group.ec2_sg.id]
    associate_public_ip_address = false
  }

  user_data = base64encode(<<-EOF
              #!/bin/bash
              yum update -y
              amazon-linux-extras enable nginx1
              yum install -y nginx
              systemctl enable nginx
              systemctl start nginx

              # write a simple index page (Terraform will substitute ${var.prefix})
              cat > /usr/share/nginx/html/index.html <<'LOCALHTML'
              <!doctype html>
              <html>
              <head>
                <meta charset="utf-8">
                <title>${var.prefix} - app</title>
              </head>
              <body>
                <h1>${var.prefix} - served by $(hostname)</h1>
                <p>This is a sample HA instance.</p>
              </body>
              </html>
              LOCALHTML

              chown nginx:nginx /usr/share/nginx/html/index.html
              chmod 644 /usr/share/nginx/html/index.html
              EOF
  )

  tag_specifications {
    resource_type = "instance"
    tags = {
      Name = "${var.prefix}-asg-instance"
    }
  }
}

#####################
# Auto Scaling Group (attach to TG)
#####################
resource "aws_autoscaling_group" "asg" {
  name                      = "${var.prefix}-asg"
  launch_template {
    id      = aws_launch_template.web_lt.id
    version = "$Latest"
  }
  vpc_zone_identifier       = var.private_subnet_ids
  min_size                  = var.min_size
  max_size                  = var.max_size
  desired_capacity          = var.desired_capacity
  health_check_type         = "EC2"
  health_check_grace_period = 120

  target_group_arns = [aws_lb_target_group.tg.arn]

  tag {
    key                 = "Name"
    value               = "${var.prefix}-asg-instance"
    propagate_at_launch = true
  }

  lifecycle {
    create_before_destroy = true
  }
}

#####################
# Outputs
#####################
output "alb_dns_name" {
  value = aws_lb.alb.dns_name
}

output "tg_arn" {
  value = aws_lb_target_group.tg.arn
}

output "asg_name" {
  value = aws_autoscaling_group.asg.name
}
