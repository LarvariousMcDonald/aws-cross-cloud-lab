# "Chinese Christmas Pound Cakes": a private server only Jensen Huang can operate or log in to.
# Run after stage 3 and a SCIM sync. It sits in the stage 1 VPC, so destroy this BEFORE stage 1.
terraform {
  required_version = ">= 1.5.0"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }
}

variable "region" {
  type    = string
  default = "us-east-1"
}

variable "allowed_account_ids" {
  type        = list(string)
  description = "AWS account IDs Terraform may deploy to"
}

variable "owner_upn" {
  type        = string
  description = "Entra UPN of the one user who can operate the server"
}

provider "aws" {
  region              = var.region
  allowed_account_ids = var.allowed_account_ids
}

locals {
  server_name = "Chinese Christmas Pound Cakes"
  # Deliberately NOT Project=BalericaBank, so BalericaBank-Operator cannot touch it.
  tags = {
    Project     = "ChristmasPoundCakes"
    Environment = "SEIR"
    Application = "ChristmasPoundCakes"
  }
  account_id        = data.aws_caller_identity.current.account_id
  instance_arn      = one(data.aws_ssoadmin_instances.this.arns)
  identity_store_id = one(data.aws_ssoadmin_instances.this.identity_store_ids)
}

data "aws_caller_identity" "current" {}

data "aws_ssoadmin_instances" "this" {}

data "aws_vpc" "main" {
  tags = { Name = "balerica-bank-vpc" }
}

data "aws_subnet" "private" {
  vpc_id = data.aws_vpc.main.id
  tags   = { Name = "balerica-private-a" }
}

data "aws_ssm_parameter" "al2023" {
  name = "/aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-x86_64"
}

data "aws_identitystore_user" "owner" {
  identity_store_id = local.identity_store_id
  alternate_identifier {
    unique_attribute {
      attribute_path  = "UserName"
      attribute_value = var.owner_upn
    }
  }
}

# --- Server ---

resource "aws_iam_role" "server" {
  name = "ChristmasPoundCakesEC2Role"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "ec2.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })
  tags = local.tags
}

resource "aws_iam_role_policy_attachment" "ssm" {
  role       = aws_iam_role.server.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

resource "aws_iam_instance_profile" "server" {
  name = "ChristmasPoundCakesEC2Role"
  role = aws_iam_role.server.name
  tags = local.tags
}

# No inbound rules and no SSH key: log in through Session Manager only.
resource "aws_security_group" "server" {
  name        = "christmas-pound-cakes"
  description = "Chinese Christmas Pound Cakes - no inbound, managed through SSM"
  vpc_id      = data.aws_vpc.main.id
  tags        = merge(local.tags, { Name = "christmas-pound-cakes" })
}

resource "aws_vpc_security_group_egress_rule" "server" {
  security_group_id = aws_security_group.server.id
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "-1"
}

resource "aws_instance" "server" {
  ami                    = data.aws_ssm_parameter.al2023.insecure_value
  instance_type          = "t3.micro"
  subnet_id              = data.aws_subnet.private.id
  vpc_security_group_ids = [aws_security_group.server.id]
  iam_instance_profile   = aws_iam_instance_profile.server.name

  metadata_options {
    http_tokens = "required"
  }

  root_block_device {
    volume_type = "gp3"
    encrypted   = true
    tags        = merge(local.tags, { Name = "${local.server_name}-root" })
  }

  tags = merge(local.tags, { Name = local.server_name })

  lifecycle {
    ignore_changes = [ami]
  }

  depends_on = [
    aws_iam_role_policy_attachment.ssm,
    aws_vpc_security_group_egress_rule.server,
  ]
}

# --- Jensen's access: this one server only ---

data "aws_iam_policy_document" "owner" {
  statement {
    sid = "Discovery"
    actions = [
      "ec2:DescribeInstances",
      "ec2:DescribeInstanceStatus",
      "ec2:DescribeTags",
      "ssm:DescribeInstanceInformation",
      "ssm:DescribeSessions",
      "ssm:GetConnectionStatus",
    ]
    resources = ["*"]
  }

  statement {
    sid       = "OperateThisServer"
    actions   = ["ec2:StartInstances", "ec2:StopInstances", "ec2:RebootInstances"]
    resources = [aws_instance.server.arn]
  }

  statement {
    sid     = "LogInToThisServer"
    actions = ["ssm:StartSession"]
    resources = [
      aws_instance.server.arn,
      "arn:aws:ssm:${var.region}:${local.account_id}:document/SSM-SessionManagerRunShell",
    ]
    condition {
      test     = "BoolIfExists"
      variable = "ssm:SessionDocumentAccessCheck"
      values   = ["true"]
    }
  }

  statement {
    sid       = "ManageOwnSessions"
    actions   = ["ssm:TerminateSession", "ssm:ResumeSession"]
    resources = ["arn:aws:ssm:${var.region}:${local.account_id}:session/*"]
    condition {
      test     = "StringLike"
      variable = "ssm:resourceTag/aws:ssmmessages:session-id"
      values   = ["&{aws:userid}"]
    }
  }
}

resource "aws_ssoadmin_permission_set" "owner" {
  name             = "ChristmasPoundCakes-Owner"
  description      = "Log in to and operate the Chinese Christmas Pound Cakes server only"
  instance_arn     = local.instance_arn
  session_duration = "PT1H"
}

resource "aws_ssoadmin_permission_set_inline_policy" "owner" {
  instance_arn       = local.instance_arn
  permission_set_arn = aws_ssoadmin_permission_set.owner.arn
  inline_policy      = data.aws_iam_policy_document.owner.json
}

# Assigned to the one user, not a group.
resource "aws_ssoadmin_account_assignment" "owner" {
  instance_arn       = local.instance_arn
  permission_set_arn = aws_ssoadmin_permission_set.owner.arn
  principal_type     = "USER"
  principal_id       = data.aws_identitystore_user.owner.user_id
  target_type        = "AWS_ACCOUNT"
  target_id          = local.account_id
  depends_on         = [aws_ssoadmin_permission_set_inline_policy.owner]
}

output "instance_id" {
  value = aws_instance.server.id
}

output "permission_set_arn" {
  value = aws_ssoadmin_permission_set.owner.arn
}
