#############################
# main.tf
# EC2 + Nginx static resume hosting
# Prefix default: Kshitiz_Namdeo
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
# Variables - edit as needed
#####################
variable "prefix" {
  type    = string
  default = "Kshitiz_Namdeo"
}

variable "aws_region" {
  type    = string
  default = "us-east-1"
}

# Pass a public subnet id (one of your public subnets)
variable "public_subnet_id" {
  description = "Public subnet id where EC2 will be launched"
  type        = string
  default     = "" # set this or pass via -var
}

# Optional - your home IP to allow SSH. Use format: "x.x.x.x/32"
variable "my_ip" {
  description = "Your public IP with /32 to allow SSH (leave empty to disallow SSH)."
  type        = string
  default     = ""
}

# Instance type: t2.micro is Free Tier eligible
variable "instance_type" {
  type    = string
  default = "t2.micro"
}

#####################
# IAM role for SSM (optional, recommended) - so you can use Session Manager
#####################
resource "aws_iam_role" "ssm_role" {
  name = "${var.prefix}_ssm_role"
  assume_role_policy = data.aws_iam_policy_document.ssm_assume.json
  tags = { Name = "${var.prefix}_ssm_role" }
}

data "aws_iam_policy_document" "ssm_assume" {
  statement {
    effect = "Allow"
    principals {
      type        = "Service"
      identifiers = ["ec2.amazonaws.com"]
    }
    actions = ["sts:AssumeRole"]
  }
}

resource "aws_iam_role_policy_attachment" "ssm_attach" {
  role       = aws_iam_role.ssm_role.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

resource "aws_iam_instance_profile" "ssm_instance_profile" {
  name = "${var.prefix}_ssm_instance_profile"
  role = aws_iam_role.ssm_role.name
}

#####################
# Security Group
#####################
resource "aws_security_group" "web_sg" {
  name        = "${var.prefix}_web_sg"
  description = "Allow HTTP and SSH (SSH only from my_ip if provided)"
  vpc_id      = data.aws_subnet.public_subnet.vpc_id

  tags = { Name = "${var.prefix}_web_sg" }
}

# Allow HTTP from anywhere
resource "aws_security_group_rule" "allow_http" {
  type              = "ingress"
  from_port         = 80
  to_port           = 80
  protocol          = "tcp"
  cidr_blocks       = ["0.0.0.0/0"]
  security_group_id = aws_security_group.web_sg.id
  description       = "Allow HTTP"
}

# Allow SSH only from your IP if provided
resource "aws_security_group_rule" "allow_ssh_from_myip" {
  count             = var.my_ip != "" ? 1 : 0
  type              = "ingress"
  from_port         = 22
  to_port           = 22
  protocol          = "tcp"
  cidr_blocks       = [var.my_ip]
  security_group_id = aws_security_group.web_sg.id
  description       = "Allow SSH from my IP"
}

# Outbound allow all
resource "aws_security_group_rule" "egress_all" {
  type              = "egress"
  from_port         = 0
  to_port           = 0
  protocol          = "-1"
  cidr_blocks       = ["0.0.0.0/0"]
  security_group_id = aws_security_group.web_sg.id
}

#####################
# Data: public subnet (must match var.public_subnet_id)
#####################
data "aws_subnet" "public_subnet" {
  id = var.public_subnet_id
}

#####################
# EC2 Instance
#####################
resource "aws_instance" "web" {
  ami                         = data.aws_ami.amazon_linux.id
  instance_type               = var.instance_type
  subnet_id                   = data.aws_subnet.public_subnet.id
  associate_public_ip_address = true
  iam_instance_profile        = aws_iam_instance_profile.ssm_instance_profile.name
  vpc_security_group_ids      = [aws_security_group.web_sg.id]
  tags = {
    Name = "${var.prefix}_nginx_web"
  }

  user_data = <<-EOF
              #!/bin/bash
              # update and install nginx
              yum update -y
              amazon-linux-extras enable nginx1
              yum install -y nginx
              systemctl enable nginx
              systemctl start nginx

              # simple hardening: create non-root user for maintenance (example)
              useradd -m webadmin || true
              # put a default resume into index.html - replace this with your resume
              cat > /usr/share/nginx/html/index.html <<'HTML'
              <!doctype html>
              <html>
              <head><meta charset="utf-8"><title>Resume - Kshitiz Namdeo</title></head>
              <body style="font-family: Arial, sans-serif; margin: 40px;">
              <h1>Kshitiz Namdeo - Resume (Sample)</h1>
              <p>This is a placeholder resume. Replace with your resume content.</p>
              <h2>Contact</h2>
              <p>Email: you@example.com</p>
              <h2>Skills</h2>
              <ul><li>Java</li><li>Web Development</li></ul>
              <h2>Projects</h2>
              <p>Dermatologist Manifestation (Twacha Sandhan) - ML project</p>
              </body>
              </html>
              HTML

              # adjust permissions
              chown nginx:nginx /usr/share/nginx/html/index.html
              chmod 644 /usr/share/nginx/html/index.html
              EOF
}

# pick a recent Amazon Linux 2 AMI
data "aws_ami" "amazon_linux" {
  most_recent = true
  owners      = ["137112412989"] # Amazon
  filter {
    name   = "name"
    values = ["amzn2-ami-hvm-*-x86_64-gp2"]
  }
}

#####################
# Outputs
#####################
output "instance_id" {
  value = aws_instance.web.id
}

output "public_ip" {
  value = aws_instance.web.public_ip
}

output "public_dns" {
  value = aws_instance.web.public_dns
}

output "web_sg_id" {
  value = aws_security_group.web_sg.id
}