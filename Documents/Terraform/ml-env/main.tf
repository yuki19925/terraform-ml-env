terraform {
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }
  required_version = ">= 1.0"
}

provider "aws" {
  region = var.aws_region
}

# Data source for latest Amazon Linux 2 AMI (dynamic, avoids hard-coded ID expiration)
data "aws_ami" "amazon_linux" {
  most_recent = true
  owners      = ["amazon"]

  filter {
    name   = "name"
    values = ["amzn2-ami-hvm-*-x86_64-gp2"]
  }

  filter {
    name   = "virtualization-type"
    values = ["hvm"]
  }
}

# VPC
resource "aws_vpc" "ml_vpc" {
  cidr_block = var.vpc_cidr
  tags = {
    Name = "ml-vpc"
  }
}

resource "aws_subnet" "ml_subnet" {
  vpc_id     = aws_vpc.ml_vpc.id
  cidr_block = var.subnet_cidr
  tags = {
    Name = "ml-subnet"
  }
}
# Internet Gateway for public access
resource "aws_internet_gateway" "ml_igw" {
  vpc_id = aws_vpc.ml_vpc.id
  tags = {
    Name = "ml-igw"
  }
}

# Route Table with public route (0.0.0.0/0 to IGW)
resource "aws_route_table" "ml_rt" {
  vpc_id = aws_vpc.ml_vpc.id
  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.ml_igw.id
  }
  tags = {
    Name = "ml-public-rt"
  }
}

# Associate Route Table to Subnet
resource "aws_route_table_association" "ml_rta" {
  subnet_id      = aws_subnet.ml_subnet.id
  route_table_id = aws_route_table.ml_rt.id
}

# S3 Data Lake (remote module from GitHub)
module "s3_datalake" {
  source      = "git::https://github.com/yuki19925/terraform-s3-module.git?ref=main"
  bucket_name = var.s3_bucket_name
}

# IAM Role for EC2 access S3
resource "aws_iam_role" "ec2_s3_role" {
  name = "ec2-s3-access-role"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Action = "sts:AssumeRole"
      Effect = "Allow"
      Principal = {
        Service = "ec2.amazonaws.com"
      }
    }]
  })
}

resource "aws_iam_role_policy" "ec2_s3_policy" {
  name = "ec2-s3-access-policy"
  role = aws_iam_role.ec2_s3_role.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect = "Allow"
      Action = [
        "s3:GetObject",
        "s3:PutObject",
        "s3:ListBucket"
      ]
      Resource = [
        "arn:aws:s3:::${module.s3_datalake.bucket_name}/*",
        "arn:aws:s3:::${module.s3_datalake.bucket_name}"
      ]
    }]
  })
}

resource "aws_iam_instance_profile" "ec2_s3_profile" {
  name = "ec2-s3-profile"
  role = aws_iam_role.ec2_s3_role.name
}

# Security Group for Jupyter (SSH + port 8888)
resource "aws_security_group" "jupyter_sg" {
  vpc_id = aws_vpc.ml_vpc.id
  ingress {
    from_port   = 22
    to_port     = 22
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }
  ingress {
    from_port   = 8888
    to_port     = 8888
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }
  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
  tags = {
    Name = "jupyter-sg"
  }
}

# EC2 Jupyter Server (use dynamic AMI)
resource "aws_instance" "jupyter_ec2" {
  ami                    = data.aws_ami.amazon_linux.id
  instance_type          = var.ec2_instance_type
  subnet_id              = aws_subnet.ml_subnet.id
  associate_public_ip_address = true
  key_name               = "terraform-ssh-key"
  iam_instance_profile   = aws_iam_instance_profile.ec2_s3_profile.name
  vpc_security_group_ids = [aws_security_group.jupyter_sg.id]

  user_data = <<-EOF
#!/bin/bash
yum update -y
yum install -y python3 pip3 git
pip3 install jupyter
jupyter notebook --generate-config --allow-root
sed -i 's/#c.NotebookApp.ip = "localhost"/c.NotebookApp.ip = "0.0.0.0"/' /root/.jupyter/jupyter_notebook_config.py
sed -i 's/#c.NotebookApp.port = 8888/c.NotebookApp.port = 8888/' /root/.jupyter/jupyter_notebook_config.py
sed -i 's/#c.NotebookApp.open_browser = True/c.NotebookApp.open_browser = False/' /root/.jupyter/jupyter_notebook_config.py
sed -i 's/#c.NotebookApp.allow_remote_access = False/c.NotebookApp.allow_remote_access = True/' /root/.jupyter/jupyter_notebook_config.py
nohup jupyter notebook --ip=0.0.0.0 --port=8888 --no-browser --allow-root --token='' &
EOF

  tags = {
    Name = "jupyter-server"
  }
}

# Outputs (for easy verification)
output "s3_bucket_name" {
  value = module.s3_datalake.bucket_name
}

output "ec2_public_ip" {
  value = aws_instance.jupyter_ec2.public_ip
}

output "vpc_id" {
  value = aws_vpc.ml_vpc.id
}
