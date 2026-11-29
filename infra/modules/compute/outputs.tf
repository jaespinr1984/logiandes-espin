output "lb_ip_publica" {
  description = "IP pública del balanceador (usar como $LB en las pruebas)."
  value       = aws_instance.lb.public_ip
}

output "lb_url" {
  description = "URL del servicio detrás del balanceador."
  value       = "http://${aws_instance.lb.public_ip}"
}

output "bastion_ip_publica" {
  description = "IP pública del bastión (único punto con SSH expuesto)."
  value       = aws_instance.bastion.public_ip
}

output "nodos_app" {
  description = "Nodos de aplicación: nombre => { zona, ip privada, id }."
  value = {
    for k, n in aws_instance.app : k => {
      zona       = n.availability_zone
      ip_privada = n.private_ip
      id         = n.id
    }
  }
}
