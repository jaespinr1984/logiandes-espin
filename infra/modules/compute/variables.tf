variable "nombre" {
  description = "Prefijo para nombrar los recursos."
  type        = string
}

variable "subredes_app" {
  description = "Mapa zona => { id, cidr } de subred privada de aplicación (salida del módulo network)."
  type = map(object({
    id   = string
    cidr = string
  }))
}

variable "subred_publica" {
  description = "Id de la subred pública donde van el balanceador y el bastión."
  type        = string
}

variable "grupos_seguridad" {
  description = "Ids de grupos de seguridad por rol: lb, bastion, app."
  type = object({
    lb      = string
    bastion = string
    app     = string
  })
}

variable "nodos_por_zona" {
  description = "Nodos de aplicación por zona. Total = nodos_por_zona × número de zonas (≥ 2)."
  type        = number
  default     = 1

  validation {
    condition     = var.nodos_por_zona >= 1
    error_message = "Debe haber al menos 1 nodo por zona."
  }
}

variable "tipo_instancia" {
  description = "Tipo de instancia EC2 (elegible para capa gratuita/créditos)."
  type        = string
  default     = "t3.micro"
}

variable "ssh_public_key" {
  description = "Contenido de la llave PÚBLICA SSH del administrador (nunca la privada)."
  type        = string
}

variable "usuario_admin" {
  description = "Único usuario con acceso SSH en todos los nodos."
  type        = string
  default     = "deploy"
}

variable "puerto_app" {
  description = "Puerto del servicio de aplicación."
  type        = number
  default     = 8080
}

variable "health_check" {
  description = "Health check del balanceador. Tiempo máximo de retiro ≈ interval × unhealthy_threshold (+ timeout)."
  type = object({
    path                = string
    interval            = number
    unhealthy_threshold = number
    healthy_threshold   = optional(number, 2)
    timeout             = optional(number, 2)
  })
  default = { path = "/healthz", interval = 10, unhealthy_threshold = 2 }

  validation {
    condition     = var.health_check.interval * var.health_check.unhealthy_threshold + var.health_check.timeout < 30
    error_message = "El nodo caído debe retirarse en menos de 30 s (interval × unhealthy_threshold + timeout < 30)."
  }
}

variable "cloud_init_path" {
  description = "Ruta a la plantilla cloud-init (endurecimiento SSH, servicio de prueba y HAProxy)."
  type        = string
}
