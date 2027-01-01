# Gate 02: BALBANK-APP01, its workload role, and the domain join.

resource "aws_iam_role" "app" {
  name = "BalericaLegacyBankEC2Role"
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

resource "aws_iam_role_policy_attachment" "app" {
  for_each = toset([
    "AmazonSSMManagedInstanceCore",
    "AmazonSSMDirectoryServiceAccess",
  ])
  role       = aws_iam_role.app.name
  policy_arn = "arn:aws:iam::aws:policy/${each.value}"
}

resource "aws_iam_instance_profile" "app" {
  name = "BalericaLegacyBankEC2Role"
  role = aws_iam_role.app.name
  tags = local.tags
}

# No inbound rules at all: administer through Systems Manager, not public RDP.
resource "aws_security_group" "app" {
  name        = "balerica-app"
  description = "BALBANK-APP01 - no inbound, managed through SSM"
  vpc_id      = aws_vpc.main.id
  tags        = merge(local.tags, { Name = "balerica-app" })
}

resource "aws_vpc_security_group_egress_rule" "app" {
  security_group_id = aws_security_group.app.id
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "-1"
}

data "aws_ssm_parameter" "windows_2025" {
  name = "/aws/service/ami-windows-latest/Windows_Server-2025-English-Full-Base"
}

resource "aws_instance" "app" {
  ami                    = data.aws_ssm_parameter.windows_2025.insecure_value
  instance_type          = var.app_instance_type
  subnet_id              = aws_subnet.private[0].id
  vpc_security_group_ids = [aws_security_group.app.id]
  iam_instance_profile   = aws_iam_instance_profile.app.name

  metadata_options {
    http_tokens = "required"
  }

  root_block_device {
    volume_type = "gp3"
    volume_size = 50
    encrypted   = true
    tags        = merge(local.tags, { Name = "BALBANK-APP01-root" })
  }

  tags = merge(local.tags, { Name = "BALBANK-APP01" })

  # A newer Windows AMI must not silently replace a domain-joined server.
  lifecycle {
    ignore_changes = [ami]
  }

  depends_on = [
    aws_iam_role_policy_attachment.app,
    aws_route_table_association.private,
    aws_vpc_security_group_egress_rule.app,
  ]
}

# Gate 02 warns that the EC2 Name tag does not set the Windows hostname. So
# rename first (exit 3010 = SSM reboots, then reruns the step), then join.
resource "aws_ssm_document" "rename_and_join" {
  name            = "Balerica-RenameAndDomainJoin"
  document_type   = "Command"
  document_format = "JSON"
  content = jsonencode({
    schemaVersion = "2.2"
    description   = "Rename the computer to BALBANK-APP01, then join corp.balericabank.com"
    mainSteps = [
      {
        action = "aws:runPowerShellScript"
        name   = "renameComputer"
        inputs = {
          runCommand = [
            "$ErrorActionPreference = 'Stop'",
            "if ($env:COMPUTERNAME -ne 'BALBANK-APP01') {",
            "  Rename-Computer -NewName 'BALBANK-APP01' -Force",
            "  exit 3010",
            "}",
          ]
        }
      },
      {
        action = "aws:domainJoin"
        name   = "domainJoin"
        inputs = {
          directoryId    = aws_directory_service_directory.corp.id
          directoryName  = aws_directory_service_directory.corp.name
          dnsIpAddresses = sort(aws_directory_service_directory.corp.dns_ip_addresses)
        }
      },
    ]
  })
  tags = local.tags
}

resource "aws_ssm_association" "rename_and_join" {
  name             = aws_ssm_document.rename_and_join.name
  association_name = "balerica-domain-join"
  targets {
    key    = "InstanceIds"
    values = [aws_instance.app.id]
  }
}
