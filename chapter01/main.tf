terraform {
  required_version = ">= 1.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }
}

provider "aws" {
  region = var.region
}

resource "aws_vpc" "main" {
  cidr_block           = var.vpc_cidr
  enable_dns_hostnames = true
  enable_dns_support   = true

  tags = {
    Name = "terraform-tutorial-vpc"
  }
}

resource "aws_subnet" "public" {
  vpc_id                  = aws_vpc.main.id
  cidr_block              = "10.0.1.0/24"
  availability_zone       = "${var.region}a"
  map_public_ip_on_launch = true

  tags = {
    Name = "terraform-tutorial-public-subnet"
  }
}

resource "aws_internet_gateway" "main" {
  vpc_id = aws_vpc.main.id

  tags = {
    Name = "terraform-tutorial-igw"
  }
}

# 現在のAWSアカウントIDを取得
data "aws_caller_identity" "current" {}

# VPCフローログ用のKMSキー
resource "aws_kms_key" "vpc_flow_log" {
  description             = "KMS key for VPC Flow Logs encryption"
  deletion_window_in_days = 7
  enable_key_rotation     = true

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "Enable IAM User Permissions"
        Effect = "Allow"
        Principal = {
          AWS = "arn:aws:iam::${data.aws_caller_identity.current.account_id}:root"
        }
        Action   = "kms:*"
        Resource = "*"
      },
      {
        Sid    = "Allow CloudWatch Logs"
        Effect = "Allow"
        Principal = {
          Service = "logs.${var.region}.amazonaws.com"
        }
        Action = [
          "kms:Encrypt",
          "kms:Decrypt",
          "kms:ReEncrypt*",
          "kms:GenerateDataKey*",
          "kms:CreateGrant",
          "kms:DescribeKey"
        ]
        Resource = "*"
        Condition = {
          ArnLike = {
            "kms:EncryptionContext:aws:logs:arn" = "arn:aws:logs:${var.region}:${data.aws_caller_identity.current.account_id}:*"
          }
        }
      }
    ]
  })

  tags = {
    Name = "terraform-tutorial-vpc-flow-log-key"
  }
}

resource "aws_kms_alias" "vpc_flow_log" {
  name          = "alias/terraform-tutorial-vpc-flow-log"
  target_key_id = aws_kms_key.vpc_flow_log.key_id
}

# VPCフローログ用のCloudWatch Logsグループ
resource "aws_cloudwatch_log_group" "vpc_flow_log" {
  name              = "/aws/vpc/terraform-tutorial"
  retention_in_days = 365
  kms_key_id        = aws_kms_key.vpc_flow_log.arn

  tags = {
    Name = "terraform-tutorial-vpc-flow-log"
  }
}

# VPCフローログ用のIAMロール
resource "aws_iam_role" "vpc_flow_log" {
  name = "terraform-tutorial-vpc-flow-log-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Action = "sts:AssumeRole"
        Effect = "Allow"
        Principal = {
          Service = "vpc-flow-logs.amazonaws.com"
        }
      }
    ]
  })

  tags = {
    Name = "terraform-tutorial-vpc-flow-log-role"
  }
}

# VPCフローログ用のIAMポリシー
resource "aws_iam_role_policy" "vpc_flow_log" {
  name = "terraform-tutorial-vpc-flow-log-policy"
  role = aws_iam_role.vpc_flow_log.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Action = [
          "logs:CreateLogGroup",
          "logs:CreateLogStream",
          "logs:PutLogEvents",
          "logs:DescribeLogGroups",
          "logs:DescribeLogStreams"
        ]
        Effect = "Allow"
        Resource = [
          aws_cloudwatch_log_group.vpc_flow_log.arn,
          "${aws_cloudwatch_log_group.vpc_flow_log.arn}:*"
        ]
      }
    ]
  })
}

# VPCフローログ
resource "aws_flow_log" "main" {
  iam_role_arn    = aws_iam_role.vpc_flow_log.arn
  log_destination = aws_cloudwatch_log_group.vpc_flow_log.arn
  traffic_type    = "ALL"
  vpc_id          = aws_vpc.main.id

  tags = {
    Name = "terraform-tutorial-vpc-flow-log"
  }
}

# デフォルトセキュリティグループの制限
resource "aws_default_security_group" "default" {
  vpc_id = aws_vpc.main.id

  # すべてのトラフィックを拒否（ingressとegressを空にする）

  tags = {
    Name = "terraform-tutorial-default-sg-restricted"
  }
}
