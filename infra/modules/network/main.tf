# Módulo network: VPC segmentada + grupos de seguridad (firewall) de mínimo privilegio.
#   Subred pública   10.0.1.0/24            -> balanceador y bastión (con salida a Internet)
#   Subredes de app  10.0.11.0/24, .12.0/24 -> una por zona, SIN ruta a Internet
#   Subredes datos   10.0.21.0/24, .22.0/24 -> una por zona, SIN ruta a Internet (PostgreSQL en Tarea 3)

resource "aws_vpc" "this" {
  cidr_block           = var.cidr
  enable_dns_support   = true
  enable_dns_hostnames = true
  tags                 = { Name = "${var.nombre}-vpc" }
}

resource "aws_internet_gateway" "this" {
  vpc_id = aws_vpc.this.id
  tags   = { Name = "${var.nombre}-igw" }
}

# ---------- Subredes ----------
resource "aws_subnet" "publica" {
  vpc_id                  = aws_vpc.this.id
  cidr_block              = cidrsubnet(var.cidr, 8, 1) # 10.0.1.0/24
  availability_zone       = var.zonas[0]
  map_public_ip_on_launch = false # la IP pública se asigna solo a LB y bastión
  tags                    = { Name = "${var.nombre}-publica", capa = "publica" }
}

resource "aws_subnet" "app" {
  for_each          = { for i, z in var.zonas : z => i }
  vpc_id            = aws_vpc.this.id
  cidr_block        = cidrsubnet(var.cidr, 8, 11 + each.value) # 10.0.11.0/24, 10.0.12.0/24
  availability_zone = each.key
  tags              = { Name = "${var.nombre}-app-${each.key}", capa = "aplicacion" }
}

resource "aws_subnet" "datos" {
  for_each          = { for i, z in var.zonas : z => i }
  vpc_id            = aws_vpc.this.id
  cidr_block        = cidrsubnet(var.cidr, 8, 21 + each.value) # 10.0.21.0/24, 10.0.22.0/24
  availability_zone = each.key
  tags              = { Name = "${var.nombre}-datos-${each.key}", capa = "datos" }
}

# ---------- Tablas de rutas ----------
resource "aws_route_table" "publica" {
  vpc_id = aws_vpc.this.id
  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.this.id
  }
  tags = { Name = "${var.nombre}-rt-publica" }
}

resource "aws_route_table_association" "publica" {
  subnet_id      = aws_subnet.publica.id
  route_table_id = aws_route_table.publica.id
}

# Tabla privada: solo la ruta local de la VPC (no hay NAT ni salida a Internet).
resource "aws_route_table" "privada" {
  vpc_id = aws_vpc.this.id
  tags   = { Name = "${var.nombre}-rt-privada" }
}

resource "aws_route_table_association" "app" {
  for_each       = aws_subnet.app
  subnet_id      = each.value.id
  route_table_id = aws_route_table.privada.id
}

resource "aws_route_table_association" "datos" {
  for_each       = aws_subnet.datos
  subnet_id      = each.value.id
  route_table_id = aws_route_table.privada.id
}

# ---------- Grupos de seguridad (todo lo no listado queda denegado) ----------
resource "aws_security_group" "lb" {
  name        = "${var.nombre}-sg-lb"
  description = "Balanceador: 80/443 desde Internet"
  vpc_id      = aws_vpc.this.id
  tags        = { Name = "${var.nombre}-sg-lb" }
}

resource "aws_security_group" "bastion" {
  name        = "${var.nombre}-sg-bastion"
  description = "Bastion: SSH solo desde la IP del administrador"
  vpc_id      = aws_vpc.this.id
  tags        = { Name = "${var.nombre}-sg-bastion" }
}

resource "aws_security_group" "app" {
  name        = "${var.nombre}-sg-app"
  description = "Nodos de aplicacion: 8080 desde LB, 22 desde bastion"
  vpc_id      = aws_vpc.this.id
  tags        = { Name = "${var.nombre}-sg-app" }
}

resource "aws_security_group" "datos" {
  name        = "${var.nombre}-sg-datos"
  description = "Datos: 5432 solo desde nodos de aplicacion (reservado Tarea 3)"
  vpc_id      = aws_vpc.this.id
  tags        = { Name = "${var.nombre}-sg-datos" }
}

# Entradas (matriz de la Tabla 2)
resource "aws_vpc_security_group_ingress_rule" "lb_web" {
  for_each          = toset(["80", "443"])
  security_group_id = aws_security_group.lb.id
  description       = "Trafico de usuarios"
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "tcp"
  from_port         = tonumber(each.key)
  to_port           = tonumber(each.key)
}

resource "aws_vpc_security_group_ingress_rule" "bastion_ssh" {
  security_group_id = aws_security_group.bastion.id
  description       = "Acceso administrativo"
  cidr_ipv4         = var.admin_cidr
  ip_protocol       = "tcp"
  from_port         = 22
  to_port           = 22
}

resource "aws_vpc_security_group_ingress_rule" "app_desde_lb" {
  security_group_id            = aws_security_group.app.id
  description                  = "Trafico de aplicacion y health checks"
  referenced_security_group_id = aws_security_group.lb.id
  ip_protocol                  = "tcp"
  from_port                    = var.puerto_app
  to_port                      = var.puerto_app
}

resource "aws_vpc_security_group_ingress_rule" "app_ssh_desde_bastion" {
  security_group_id            = aws_security_group.app.id
  description                  = "Administracion via ProxyJump"
  referenced_security_group_id = aws_security_group.bastion.id
  ip_protocol                  = "tcp"
  from_port                    = 22
  to_port                      = 22
}

resource "aws_vpc_security_group_ingress_rule" "datos_desde_app" {
  security_group_id            = aws_security_group.datos.id
  description                  = "Reservado PostgreSQL (Tarea 3)"
  referenced_security_group_id = aws_security_group.app.id
  ip_protocol                  = "tcp"
  from_port                    = 5432
  to_port                      = 5432
}

# Salidas mínimas (los SG son con estado: las respuestas siempre se permiten)
resource "aws_vpc_security_group_egress_rule" "lb_a_app" {
  security_group_id            = aws_security_group.lb.id
  description                  = "Reenvio a nodos de aplicacion"
  referenced_security_group_id = aws_security_group.app.id
  ip_protocol                  = "tcp"
  from_port                    = var.puerto_app
  to_port                      = var.puerto_app
}

resource "aws_vpc_security_group_egress_rule" "lb_paquetes" {
  for_each          = toset(["80", "443"])
  security_group_id = aws_security_group.lb.id
  description       = "Descarga de paquetes (instalar HAProxy)"
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "tcp"
  from_port         = tonumber(each.key)
  to_port           = tonumber(each.key)
}

resource "aws_vpc_security_group_egress_rule" "bastion_a_app" {
  security_group_id            = aws_security_group.bastion.id
  description                  = "SSH hacia nodos de aplicacion"
  referenced_security_group_id = aws_security_group.app.id
  ip_protocol                  = "tcp"
  from_port                    = 22
  to_port                      = 22
}

resource "aws_vpc_security_group_egress_rule" "app_a_datos" {
  security_group_id            = aws_security_group.app.id
  description                  = "Hacia PostgreSQL (Tarea 3)"
  referenced_security_group_id = aws_security_group.datos.id
  ip_protocol                  = "tcp"
  from_port                    = 5432
  to_port                      = 5432
}
