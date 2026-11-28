variable "project_name" {
  description = "Nombre corto del proyecto usado en nombres y etiquetas."
  type        = string
}
variable "environment" {
  description = "Ambiente de despliegue."
  type        = string
}
variable "vpc_cidr" {
  description = "CIDR principal de la VPC."
  type        = string
  validation { condition = can(cidrnetmask(var.vpc_cidr)); error_message = "vpc_cidr debe ser un CIDR válido." }
}
variable "availability_zones" {
  description = "Dos zonas de disponibilidad distintas."
  type        = list(string)
  validation { condition = length(distinct(var.availability_zones)) >= 2; error_message = "Se requieren al menos dos zonas distintas." }
}
variable "admin_cidr" {
  description = "IP pública del administrador en formato /32."
  type        = string
  validation { condition = can(cidrhost(var.admin_cidr, 0)) && endswith(var.admin_cidr, "/32"); error_message = "admin_cidr debe ser una IPv4 /32." }
}
variable "app_port" {
  description = "Puerto HTTP interno de la aplicación."
  type        = number
  default     = 8080
}
variable "tags" {
  description = "Etiquetas adicionales."
  type        = map(string)
  default     = {}
}
