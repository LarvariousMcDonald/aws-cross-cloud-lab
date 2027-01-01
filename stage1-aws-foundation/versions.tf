terraform {
  required_version = ">= 1.5.0"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.6"
    }
  }
}

# No default_tags: the control instance must NOT be tagged Project=BalericaBank.
provider "aws" {
  region              = var.region
  allowed_account_ids = var.allowed_account_ids
}
