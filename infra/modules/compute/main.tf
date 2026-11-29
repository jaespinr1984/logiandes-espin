# Módulo compute: nodos de aplicación redundantes, bastión y balanceador HAProxy.

# Imagen Amazon Linux 2023 más reciente (trae Python 3: el servicio de prueba no necesita Internet).
data "aws_ssm_parameter" "al2023" {
  name = "/aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-x86_64"
}

locals {
  # Expande zona × nodos_por_zona => { "nodo-app-1" = { zona, subred, ip }, "nodo-app-2" = {...} }
  # Cada nodo recibe una IP privada FIJA (host .10, .11, ... de su subred). Así el balanceador
  # no depende de los atributos de las instancias: destruir o recrear un nodo no toca el LB.
  zonas = sort(keys(var.subredes_app))
  nodos = {
    for idx, par in flatten([
      for z in local.zonas : [
        for n in range(var.nodos_por_zona) : {
          zona   = z
          subred = var.subredes_app[z].id
          ip     = cidrhost(var.subredes_app[z].cidr, 10 + n)
        }
      ]
    ]) : "nodo-app-${idx + 1}" => par
  }

  comun = {
    usuario_admin  = var.usuario_admin
    ssh_public_key = trimspace(var.ssh_public_key)
    puerto_app     = var.puerto_app
    hc             = var.health_check
  }
}

resource "aws_key_pair" "admin" {
  key_name   = "${var.nombre}-admin"
  public_key = trimspace(var.ssh_public_key)
}

# ---------- Nodos de aplicación (uno o más por zona, sin IP pública) ----------
resource "aws_instance" "app" {
  for_each = local.nodos

  ami                         = data.aws_ssm_parameter.al2023.value
  instance_type               = var.tipo_instancia
  subnet_id                   = each.value.subred
  private_ip                  = each.value.ip
  vpc_security_group_ids      = [var.grupos_seguridad.app]
  key_name                    = aws_key_pair.admin.key_name
  associate_public_ip_address = false

  user_data = templatefile(var.cloud_init_path, merge(local.comun, {
    rol         = "app"
    nombre_nodo = each.key
    backends    = []
  }))
  user_data_replace_on_change = true

  metadata_options {
    http_tokens = "required" # IMDSv2 obligatorio
  }

  root_block_device {
    encrypted   = true
    volume_size = 8
  }

  tags = { Name = "${var.nombre}-${each.key}", rol = "app", zona = each.value.zona }
}

# ---------- Bastión: único punto de entrada administrativo ----------
resource "aws_instance" "bastion" {
  ami                         = data.aws_ssm_parameter.al2023.value
  instance_type               = var.tipo_instancia
  subnet_id                   = var.subred_publica
  vpc_security_group_ids      = [var.grupos_seguridad.bastion]
  key_name                    = aws_key_pair.admin.key_name
  associate_public_ip_address = true

  user_data = templatefile(var.cloud_init_path, merge(local.comun, {
    rol         = "bastion"
    nombre_nodo = "bastion"
    backends    = []
  }))
  user_data_replace_on_change = true

  metadata_options {
    http_tokens = "required"
  }

  root_block_device {
    encrypted   = true
    volume_size = 8
  }

  tags = { Name = "${var.nombre}-bastion", rol = "bastion" }
}

# ---------- Balanceador HAProxy (alternativa económica a ALB en dev) ----------
resource "aws_instance" "lb" {
  ami                         = data.aws_ssm_parameter.al2023.value
  instance_type               = var.tipo_instancia
  subnet_id                   = var.subred_publica
  vpc_security_group_ids      = [var.grupos_seguridad.lb]
  key_name                    = aws_key_pair.admin.key_name
  associate_public_ip_address = true

  # Los backends se calculan con las IP fijas (local.nodos), no con aws_instance.app:
  # así "tofu destroy -target" de un nodo no arrastra al balanceador.
  user_data = templatefile(var.cloud_init_path, merge(local.comun, {
    rol         = "lb"
    nombre_nodo = "lb"
    backends    = [for k, n in local.nodos : { nombre = k, ip = n.ip }]
  }))
  user_data_replace_on_change = true

  metadata_options {
    http_tokens = "required"
  }

  root_block_device {
    encrypted   = true
    volume_size = 8
  }

  tags = { Name = "${var.nombre}-lb", rol = "lb" }
}
