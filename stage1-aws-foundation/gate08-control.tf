# Gate 08: the negative-test target. Deliberately NOT Project=BalericaBank.
locals {
  control_tags = {
    Project     = "OtherProject"
    Environment = "SEIR"
    Application = "ControlResource"
  }
}

data "aws_ssm_parameter" "al2023" {
  name = "/aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-x86_64"
}

resource "aws_security_group" "control" {
  name        = "not-balerica-control"
  description = "NOT-BALERICA-TEST01 - no inbound or outbound"
  vpc_id      = aws_vpc.main.id
  tags        = merge(local.control_tags, { Name = "not-balerica-control" })
}

resource "aws_instance" "control" {
  ami                    = data.aws_ssm_parameter.al2023.insecure_value
  instance_type          = "t3.micro"
  subnet_id              = aws_subnet.private[1].id
  vpc_security_group_ids = [aws_security_group.control.id]

  metadata_options {
    http_tokens = "required"
  }

  root_block_device {
    volume_type = "gp3"
    encrypted   = true
    tags        = merge(local.control_tags, { Name = "NOT-BALERICA-TEST01-root" })
  }

  tags = merge(local.control_tags, { Name = "NOT-BALERICA-TEST01" })

  lifecycle {
    ignore_changes = [ami]
  }
}

# A stopped instance is enough for the Gate 11 denial test, and costs less.
resource "aws_ec2_instance_state" "control" {
  instance_id = aws_instance.control.id
  state       = "stopped"
}
