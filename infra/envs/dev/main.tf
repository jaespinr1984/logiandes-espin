module "network" {
  source     = "../../modules/network"
  nombre     = "logiandes-dev"
  cidr       = "10.0.0.0/16"
  zonas      = var.zonas
  admin_cidr = var.admin_cidr # IP pública del administrador (/32)
}

module "compute" {
  source           = "../../modules/compute"
  nombre           = "logiandes-dev"
  subredes_app     = module.network.subredes_app # una por zona
  subred_publica   = module.network.subred_publica
  grupos_seguridad = module.network.grupos_seguridad
  nodos_por_zona   = 1 # 2 zonas × 1 = 2 nodos en total
  tipo_instancia   = var.tipo_instancia
  ssh_public_key   = file(pathexpand(var.ssh_public_key_path)) # nunca la clave privada
  health_check     = { path = "/healthz", interval = 10, unhealthy_threshold = 2 }
  cloud_init_path  = "${path.module}/cloud-init.yaml"
}

# Alerta de presupuesto (exigida antes de desplegar en la Ruta A)
resource "aws_budgets_budget" "mensual" {
  name         = "logiandes-dev-mensual"
  budget_type  = "COST"
  limit_amount = tostring(var.presupuesto_mensual_usd)
  limit_unit   = "USD"
  time_unit    = "MONTHLY"

  notification {
    comparison_operator        = "GREATER_THAN"
    threshold                  = 80
    threshold_type             = "PERCENTAGE"
    notification_type          = "ACTUAL"
    subscriber_email_addresses = [var.email_alertas]
  }

  notification {
    comparison_operator        = "GREATER_THAN"
    threshold                  = 100
    threshold_type             = "PERCENTAGE"
    notification_type          = "FORECASTED"
    subscriber_email_addresses = [var.email_alertas]
  }
}
