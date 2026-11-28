variable "aws_region" { description = "Región AWS."; type = string; default = "us-east-1" }
variable "availability_zones" { description = "Dos zonas distintas."; type = list(string) }
variable "admin_cidr" { description = "IP pública administrativa /32."; type = string; sensitive = true }
variable "ssh_public_key_path" { description = "Ruta local a la clave pública."; type = string }
variable "instance_type" { description = "Tipo EC2."; type = string; default = "t3.micro" }
variable "state_passphrase" { description = "Passphrase de cifrado OpenTofu, entregada con TF_VAR_state_passphrase."; type = string; sensitive = true; validation { condition = length(var.state_passphrase) >= 20; error_message = "Use al menos 20 caracteres." } }
variable "budget_email" { description = "Correo para alertas de presupuesto."; type = string; sensitive = true }
variable "monthly_budget_usd" { description = "Presupuesto mensual USD."; type = number; default = 20 }
