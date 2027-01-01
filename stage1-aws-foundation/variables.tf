variable "region" {
  type    = string
  default = "us-east-1"
}

variable "allowed_account_ids" {
  description = "Refuse to run against any other AWS account. null disables the guard."
  type        = list(string)
  default     = null
}

variable "vpc_cidr" {
  type    = string
  default = "10.20.0.0/16"
}

variable "app_instance_type" {
  type    = string
  default = "t3.medium"
}
