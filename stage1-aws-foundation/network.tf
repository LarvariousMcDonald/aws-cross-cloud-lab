data "aws_availability_zones" "available" {
  state = "available"
  filter {
    name   = "opt-in-status"
    values = ["opt-in-not-required"]
  }
}

locals {
  tags = {
    Project     = "BalericaBank"
    Environment = "SEIR"
    Application = "BalericaLegacyBank"
  }
  azs = slice(data.aws_availability_zones.available.names, 0, 2)
}

# This VPC and its network pieces are dedicated to the lab, so Gate 08's
# "do not mislabel shared resources" rule allows the Balerica tags here.
resource "aws_vpc" "main" {
  cidr_block           = var.vpc_cidr
  enable_dns_support   = true
  enable_dns_hostnames = true
  tags                 = merge(local.tags, { Name = "balerica-bank-vpc" })
}

resource "aws_internet_gateway" "main" {
  vpc_id = aws_vpc.main.id
  tags   = merge(local.tags, { Name = "balerica-igw" })
}

resource "aws_subnet" "public" {
  vpc_id            = aws_vpc.main.id
  cidr_block        = cidrsubnet(var.vpc_cidr, 8, 1) # 10.20.1.0/24
  availability_zone = local.azs[0]
  tags              = merge(local.tags, { Name = "balerica-public-a" })
}

# 10.20.10.0/24 and 10.20.20.0/24, matching the Gate 01 example
resource "aws_subnet" "private" {
  count             = 2
  vpc_id            = aws_vpc.main.id
  cidr_block        = cidrsubnet(var.vpc_cidr, 8, (count.index + 1) * 10)
  availability_zone = local.azs[count.index]
  tags              = merge(local.tags, { Name = "balerica-private-${count.index == 0 ? "a" : "b"}" })
}

resource "aws_eip" "nat" {
  domain     = "vpc"
  tags       = merge(local.tags, { Name = "balerica-nat" })
  depends_on = [aws_internet_gateway.main]
}

# The private app server needs outbound HTTPS to reach Systems Manager and
# Directory Service. One NAT gateway is enough for a lab.
resource "aws_nat_gateway" "main" {
  allocation_id = aws_eip.nat.id
  subnet_id     = aws_subnet.public.id
  tags          = merge(local.tags, { Name = "balerica-nat" })
}

resource "aws_route_table" "public" {
  vpc_id = aws_vpc.main.id
  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.main.id
  }
  tags = merge(local.tags, { Name = "balerica-public" })
}

resource "aws_route_table_association" "public" {
  subnet_id      = aws_subnet.public.id
  route_table_id = aws_route_table.public.id
}

resource "aws_route_table" "private" {
  vpc_id = aws_vpc.main.id
  route {
    cidr_block     = "0.0.0.0/0"
    nat_gateway_id = aws_nat_gateway.main.id
  }
  tags = merge(local.tags, { Name = "balerica-private" })
}

resource "aws_route_table_association" "private" {
  count          = 2
  subnet_id      = aws_subnet.private[count.index].id
  route_table_id = aws_route_table.private.id
}
