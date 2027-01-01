# Six Entra test users, all direct members of the existing AWS_Balerica_Operators group.
# SCIM then creates them in IAM Identity Center. Signs in with your Azure CLI login.
terraform {
  required_version = ">= 1.5.0"
  required_providers {
    azuread = {
      source  = "hashicorp/azuread"
      version = "~> 3.0"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.6"
    }
  }
}

variable "tenant_id" {
  type        = string
  description = "Entra tenant ID for the lab"
}

variable "domain" {
  type        = string
  description = "Entra tenant domain, such as example.onmicrosoft.com"
}

provider "azuread" {
  tenant_id = var.tenant_id
}

locals {
  # SCIM to AWS needs a first and last name, so single-name users get "Test".
  users = {
    "theo"         = { given = "Theo", surname = "Test", display = "Theo" }
    "rob"          = { given = "Rob", surname = "Test", display = "Rob" }
    "aaron"        = { given = "Aaron", surname = "Test", display = "Aaron" }
    "sergino"      = { given = "Sergino", surname = "Test", display = "Sergino" }
    "law"          = { given = "Law", surname = "Test", display = "Law" }
    "jensen.huang" = { given = "Jensen", surname = "Huang", display = "Jensen Huang (Christmas)" }
  }
}

data "azuread_group" "operators" {
  display_name     = "AWS_Balerica_Operators"
  security_enabled = true
}

# Passwords land in terraform.tfstate in plaintext: never commit or share it.
resource "random_password" "user" {
  for_each         = local.users
  length           = 20
  min_upper        = 2
  min_lower        = 2
  min_numeric      = 2
  min_special      = 2
  override_special = "!#%*-_=+"
}

resource "azuread_user" "test" {
  for_each              = local.users
  user_principal_name   = "${each.key}@${var.domain}"
  mail_nickname         = each.key
  display_name          = each.value.display
  given_name            = each.value.given
  surname               = each.value.surname
  password              = random_password.user[each.key].result
  force_password_change = true
}

resource "azuread_group_member" "operators" {
  for_each         = local.users
  group_object_id  = data.azuread_group.operators.object_id
  member_object_id = azuread_user.test[each.key].object_id
}

output "users" {
  value = { for k, u in azuread_user.test : u.user_principal_name => u.object_id }
}

output "temporary_passwords" {
  description = "Read with: terraform output -json temporary_passwords"
  value       = { for k, u in azuread_user.test : u.user_principal_name => random_password.user[k].result }
  sensitive   = true
}
