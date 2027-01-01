# Gate 09. Run only after Gates 03-07: Identity Center must be enabled and
# SCIM must have created AWS_Balerica_Operators.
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
  type    = list(string)
  default = null
}

provider "aws" {
  region              = var.region
  allowed_account_ids = var.allowed_account_ids
}

data "aws_caller_identity" "current" {}

data "aws_ssoadmin_instances" "this" {}

locals {
  instance_arn      = one(data.aws_ssoadmin_instances.this.arns)
  identity_store_id = one(data.aws_ssoadmin_instances.this.identity_store_ids)
  account_id        = data.aws_caller_identity.current.account_id
}

data "aws_identitystore_group" "operators" {
  identity_store_id = local.identity_store_id
  alternate_identifier {
    unique_attribute {
      attribute_path  = "DisplayName"
      attribute_value = "AWS_Balerica_Operators"
    }
  }
}

resource "aws_ssoadmin_permission_set" "operator" {
  name             = "BalericaBank-Operator"
  description      = "Operational access to tagged Balerica Bank SEIR resources"
  instance_arn     = local.instance_arn
  session_duration = "PT1H"
}

# No Terminate, CreateTags or DeleteTags: the Project tag is the boundary.
data "aws_iam_policy_document" "operator" {
  statement {
    sid = "AllowEC2Discovery"
    actions = [
      "ec2:DescribeInstances",
      "ec2:DescribeInstanceStatus",
      "ec2:DescribeTags",
      "ec2:DescribeVolumes",
      "ec2:DescribeSecurityGroups",
      "ec2:DescribeSubnets",
      "ec2:DescribeVpcs",
    ]
    resources = ["*"]
  }

  statement {
    sid = "OperateBalericaBankInstances"
    actions = [
      "ec2:StartInstances",
      "ec2:StopInstances",
      "ec2:RebootInstances",
    ]
    resources = ["arn:aws:ec2:${var.region}:${local.account_id}:instance/*"]
    condition {
      test     = "StringEquals"
      variable = "aws:ResourceTag/Project"
      values   = ["BalericaBank"]
    }
    condition {
      test     = "StringEquals"
      variable = "aws:ResourceTag/Environment"
      values   = ["SEIR"]
    }
  }
}

resource "aws_ssoadmin_permission_set_inline_policy" "operator" {
  instance_arn       = local.instance_arn
  permission_set_arn = aws_ssoadmin_permission_set.operator.arn
  inline_policy      = data.aws_iam_policy_document.operator.json
}

resource "aws_ssoadmin_account_assignment" "operators" {
  instance_arn       = local.instance_arn
  permission_set_arn = aws_ssoadmin_permission_set.operator.arn
  principal_type     = "GROUP"
  principal_id       = data.aws_identitystore_group.operators.group_id
  target_type        = "AWS_ACCOUNT"
  target_id          = local.account_id
  depends_on         = [aws_ssoadmin_permission_set_inline_policy.operator]
}

output "permission_set_arn" {
  value = aws_ssoadmin_permission_set.operator.arn
}
