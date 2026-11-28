locals {
  name = "${var.project_name}-${var.environment}"
  common_tags = merge(var.tags, { Project = var.project_name, Environment = var.environment, ManagedBy = "OpenTofu" })
}

resource "aws_vpc" "this" {
  cidr_block           = var.vpc_cidr
  enable_dns_support   = true
  enable_dns_hostnames = true
  tags = merge(local.common_tags, { Name = "${local.name}-vpc" })
}

resource "aws_internet_gateway" "this" {
  vpc_id = aws_vpc.this.id
  tags   = merge(local.common_tags, { Name = "${local.name}-igw" })
}

resource "aws_subnet" "public" {
  for_each                = { for i, az in slice(var.availability_zones, 0, 2) : az => i }
  vpc_id                  = aws_vpc.this.id
  availability_zone       = each.key
  cidr_block              = cidrsubnet(var.vpc_cidr, 8, each.value)
  map_public_ip_on_launch = true
  tags = merge(local.common_tags, { Name = "${local.name}-public-${each.key}", Tier = "public" })
}

resource "aws_subnet" "app" {
  for_each          = { for i, az in slice(var.availability_zones, 0, 2) : az => i }
  vpc_id            = aws_vpc.this.id
  availability_zone = each.key
  cidr_block        = cidrsubnet(var.vpc_cidr, 8, 10 + each.value)
  tags = merge(local.common_tags, { Name = "${local.name}-app-${each.key}", Tier = "application" })
}

resource "aws_subnet" "data" {
  vpc_id            = aws_vpc.this.id
  availability_zone = var.availability_zones[0]
  cidr_block        = cidrsubnet(var.vpc_cidr, 8, 20)
  tags = merge(local.common_tags, { Name = "${local.name}-data", Tier = "data" })
}

resource "aws_route_table" "public" {
  vpc_id = aws_vpc.this.id
  route { cidr_block = "0.0.0.0/0"; gateway_id = aws_internet_gateway.this.id }
  tags = merge(local.common_tags, { Name = "${local.name}-public-rt" })
}
resource "aws_route_table_association" "public" {
  for_each       = aws_subnet.public
  subnet_id      = each.value.id
  route_table_id = aws_route_table.public.id
}

# Aplicación y datos no tienen ruta directa a Internet.
resource "aws_route_table" "app" {
  vpc_id = aws_vpc.this.id
  tags = merge(local.common_tags, { Name = "${local.name}-app-rt" })
}
resource "aws_route_table_association" "app" {
  for_each       = aws_subnet.app
  subnet_id      = each.value.id
  route_table_id = aws_route_table.app.id
}
resource "aws_route_table" "data" {
  vpc_id = aws_vpc.this.id
  tags = merge(local.common_tags, { Name = "${local.name}-data-rt" })
}
resource "aws_route_table_association" "data" {
  subnet_id      = aws_subnet.data.id
  route_table_id = aws_route_table.data.id
}

resource "aws_security_group" "alb" {
  name        = "${local.name}-alb-sg"
  description = "Usuarios hacia ALB por HTTP/HTTPS"
  vpc_id      = aws_vpc.this.id
  ingress { description = "HTTP usuarios"; from_port = 80; to_port = 80; protocol = "tcp"; cidr_blocks = ["0.0.0.0/0"] }
  ingress { description = "HTTPS usuarios"; from_port = 443; to_port = 443; protocol = "tcp"; cidr_blocks = ["0.0.0.0/0"] }
  egress  { description = "ALB hacia aplicación"; from_port = var.app_port; to_port = var.app_port; protocol = "tcp"; cidr_blocks = [var.vpc_cidr] }
  tags = merge(local.common_tags, { Name = "${local.name}-alb-sg" })
}
resource "aws_security_group" "bastion" {
  name        = "${local.name}-bastion-sg"
  description = "SSH solo desde IP administrativa"
  vpc_id      = aws_vpc.this.id
  ingress { description = "SSH administrador"; from_port = 22; to_port = 22; protocol = "tcp"; cidr_blocks = [var.admin_cidr] }
  egress  { description = "SSH hacia nodos app"; from_port = 22; to_port = 22; protocol = "tcp"; cidr_blocks = [var.vpc_cidr] }
  tags = merge(local.common_tags, { Name = "${local.name}-bastion-sg" })
}
resource "aws_security_group" "app" {
  name        = "${local.name}-app-sg"
  description = "Aplicación: HTTP desde ALB y SSH desde bastión"
  vpc_id      = aws_vpc.this.id
  ingress { description = "HTTP desde ALB"; from_port = var.app_port; to_port = var.app_port; protocol = "tcp"; security_groups = [aws_security_group.alb.id] }
  ingress { description = "SSH desde bastión"; from_port = 22; to_port = 22; protocol = "tcp"; security_groups = [aws_security_group.bastion.id] }
  egress  { description = "Respuestas y servicios AWS"; from_port = 0; to_port = 0; protocol = "-1"; cidr_blocks = ["0.0.0.0/0"] }
  tags = merge(local.common_tags, { Name = "${local.name}-app-sg" })
}
resource "aws_security_group" "data" {
  name        = "${local.name}-data-sg"
  description = "PostgreSQL solo desde nodos de aplicación"
  vpc_id      = aws_vpc.this.id
  ingress { description = "PostgreSQL desde app"; from_port = 5432; to_port = 5432; protocol = "tcp"; security_groups = [aws_security_group.app.id] }
  egress  { description = "Sin salida requerida; regla gestionada explícitamente"; from_port = 0; to_port = 0; protocol = "-1"; cidr_blocks = ["127.0.0.1/32"] }
  tags = merge(local.common_tags, { Name = "${local.name}-data-sg" })
}
