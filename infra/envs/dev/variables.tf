variable "region" {
  description = "Región de AWS (ADR-0003)."
  type        = string
  default     = "us-east-1"
}

variable "zonas" {
  description = "Zonas de disponibilidad para los nodos de aplicación."
  type        = list(string)
  default     = ["us-east-1a", "us-east-1b"]
}

variable "admin_cidr" {
  description = "IP pública del administrador con /32 (curl -s https://checkip.amazonaws.com)."
  type        = string
}

variable "ssh_public_key_path" {
  description = "Ruta a la llave PÚBLICA SSH (p. ej. ~/.ssh/logiandes.pub)."
  type        = string
}

variable "tipo_instancia" {
  description = "Tipo de instancia EC2."
  type        = string
  default     = "t3.micro"
}

variable "email_alertas" {
  description = "Correo que recibe la alerta de presupuesto."
  type        = string
}

variable "presupuesto_mensual_usd" {
  description = "Límite mensual de gasto para la alerta (USD)."
  type        = number
  default     = 10
}

variable "state_passphrase" {
  description = "Passphrase del cifrado del estado. Solo por variable de entorno TF_VAR_state_passphrase."
  type        = string
  sensitive   = true
}
