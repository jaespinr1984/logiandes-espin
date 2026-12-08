variable "nombre" {
  description = "Prefijo para nombrar los recursos (p. ej. logiandes-dev)."
  type        = string
}

variable "cidr" {
  description = "Rango de direcciones de la red virtual (VPC)."
  type        = string
  default     = "10.0.0.0/16"
}

variable "zonas" {
  description = "Zonas de disponibilidad a usar (mínimo 2). Se crea una subred de aplicación y una de datos por zona."
  type        = list(string)

  validation {
    condition     = length(var.zonas) >= 2
    error_message = "Se requieren al menos 2 zonas para tener cómputo redundante."
  }
}

variable "admin_cidr" {
  description = "IP pública del administrador en formato /32. Es el único origen con SSH al bastión."
  type        = string

  validation {
    condition     = can(cidrhost(var.admin_cidr, 0)) && endswith(var.admin_cidr, "/32")
    error_message = "admin_cidr debe ser una sola IP con máscara /32 (p. ej. 190.152.10.20/32)."
  }
}

variable "puerto_app" {
  description = "Puerto en el que escuchan los nodos de aplicación."
  type        = number
  default     = 8080
}
