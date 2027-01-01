# Gate 01: AWS Managed Microsoft AD. Creation usually takes 20-45 minutes.

# The password lands in terraform.tfstate in plaintext: never commit or share it.
resource "random_password" "directory_admin" {
  length           = 24
  min_upper        = 2
  min_lower        = 2
  min_numeric      = 2
  min_special      = 2
  override_special = "!#%*-_=+"
}

resource "aws_directory_service_directory" "corp" {
  type        = "MicrosoftAD"
  edition     = "Standard"
  name        = "corp.balericabank.com"
  short_name  = "BALBANK"
  description = "SEIR Foundations Balerica Bank Managed AD"
  password    = random_password.directory_admin.result

  vpc_settings {
    vpc_id     = aws_vpc.main.id
    subnet_ids = aws_subnet.private[*].id
  }

  tags = local.tags
}
