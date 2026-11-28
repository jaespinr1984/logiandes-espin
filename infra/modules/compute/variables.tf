variable "project_name" { description = "Nombre del proyecto."; type = string }
variable "environment" { description = "Ambiente."; type = string }
variable "vpc_id" { description = "VPC del despliegue."; type = string }
variable "public_subnet_ids" { description = "Subredes públicas del ALB; la primera aloja el bastión."; type = list(string) }
variable "app_subnet_ids" { description = "Subredes privadas de aplicación."; type = list(string) }
variable "alb_security_group_id" { description = "SG del ALB."; type = string }
variable "bastion_security_group_id" { description = "SG del bastión."; type = string }
variable "app_security_group_id" { description = "SG de aplicación."; type = string }
variable "ami_id" { description = "AMI Ubuntu compatible con cloud-init."; type = string }
variable "instance_type" { description = "Tipo EC2 de bajo costo."; type = string; default = "t3.micro" }
variable "ssh_public_key" { description = "Contenido de la clave pública SSH."; type = string; sensitive = true }
variable "app_port" { description = "Puerto interno HTTP."; type = number; default = 8080 }
variable "health_check" {
  description = "Parámetros del health check del ALB."
  type = object({ path=string, interval=number, timeout=number, healthy_threshold=number, unhealthy_threshold=number })
  default = { path="/healthz", interval=10, timeout=5, healthy_threshold=2, unhealthy_threshold=2 }
  validation { condition = var.health_check.interval * var.health_check.unhealthy_threshold < 30; error_message = "La detección teórica debe ser menor a 30 segundos." }
}
variable "tags" { description = "Etiquetas adicionales."; type = map(string); default = {} }
