#Terraform code for AWS VPC Networking Task
#Prefix: Kshitiz_Namdeo

terraform{
    required_providers{
        aws={
            source="hashicorp/aws"
            version="~>5.0"
        }
    }
    required_version=">=1.3.0"
}

provider "aws"{
    region = var.aws_region
}

#################
#Variables
#################
variable "prefix"{
    description="Resource name prefix"
    type = string
    default="Kshitiz_Namdeo"
}

variable "aws_region" {
  description = "AWS region"
  type        = string
  default     = "us-east-1"
}

#################
#VPC
#################
resource "aws_vpc" "main"{
    cidr_block="10.0.0.0/16"
    enable_dns_hostnames=true
    enable_dns_support=true

    tags={
        Name="${var.prefix}_vpc"
    }
}

##################
#Internet Gateway
##################
resource "aws_internet_gateway" "igw"{
    vpc_id=aws_vpc.main.id

    tags={
        Name="${var.prefix}_igw"
    }
}

################
#Public Subnet
################
resource "aws_subnet" "public_a"{
    vpc_id=aws_vpc.main.id
    cidr_block="10.0.1.0/24"
    availability_zone="${var.aws_region}a"
    map_public_ip_on_launch=true

    tags={
        Name="${var.prefix}_public_a"
    }
}

resource "aws_subnet" "public_b"{
    vpc_id=aws_vpc.main.id
    cidr_block="10.0.2.0/24"
    availability_zone="${var.aws_region}b"
    map_public_ip_on_launch=true

    tags={
        Name="${var.prefix}_public_b"
    }
}

#####################
# Private Subnets
#####################
resource "aws_subnet" "private_a" {
  vpc_id            = aws_vpc.main.id
  cidr_block        = "10.0.101.0/24"
  availability_zone = "${var.aws_region}a"

  tags = {
    Name = "${var.prefix}_private_a"
  }
}

resource "aws_subnet" "private_b" {
  vpc_id            = aws_vpc.main.id
  cidr_block        = "10.0.102.0/24"
  availability_zone = "${var.aws_region}b"

  tags = {
    Name = "${var.prefix}_private_b"
  }
}

#####################
# Public Route Table
#####################
resource "aws_route_table" "public_rt" {
  vpc_id = aws_vpc.main.id

  tags = {
    Name = "${var.prefix}_public_rt"
  }
}

resource "aws_route" "public_default_route" {
  route_table_id         = aws_route_table.public_rt.id
  destination_cidr_block = "0.0.0.0/0"
  gateway_id             = aws_internet_gateway.igw.id
}

resource "aws_route_table_association" "public_a_assoc" {
  subnet_id      = aws_subnet.public_a.id
  route_table_id = aws_route_table.public_rt.id
}

resource "aws_route_table_association" "public_b_assoc" {
  subnet_id      = aws_subnet.public_b.id
  route_table_id = aws_route_table.public_rt.id
}

#####################
# NAT Gateway
#####################
resource "aws_eip" "nat_eip" {
  vpc = true

  tags = {
    Name = "${var.prefix}_nat_eip"
  }
}

resource "aws_nat_gateway" "nat" {
  allocation_id = aws_eip.nat_eip.id
  subnet_id     = aws_subnet.public_a.id

  tags = {
    Name = "${var.prefix}_natgw"
  }

  depends_on = [aws_internet_gateway.igw]
}

#####################
# Private Route Table
#####################
resource "aws_route_table" "private_rt" {
  vpc_id = aws_vpc.main.id

  tags = {
    Name = "${var.prefix}_private_rt"
  }
}

resource "aws_route" "private_default_route" {
  route_table_id         = aws_route_table.private_rt.id
  destination_cidr_block = "0.0.0.0/0"
  nat_gateway_id         = aws_nat_gateway.nat.id
}

resource "aws_route_table_association" "private_a_assoc" {
  subnet_id      = aws_subnet.private_a.id
  route_table_id = aws_route_table.private_rt.id
}

resource "aws_route_table_association" "private_b_assoc" {
  subnet_id      = aws_subnet.private_b.id
  route_table_id = aws_route_table.private_rt.id
}

#####################
# Outputs
#####################
output "vpc_id" {
  value = aws_vpc.main.id
}

output "public_subnets" {
  value = [aws_subnet.public_a.id, aws_subnet.public_b.id]
}

output "private_subnets" {
  value = [aws_subnet.private_a.id, aws_subnet.private_b.id]
}

output "nat_gateway_id" {
  value = aws_nat_gateway.nat.id
}