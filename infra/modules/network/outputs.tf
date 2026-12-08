output "vpc_id" {
  description = "Id de la VPC."
  value       = aws_vpc.this.id
}

output "subred_publica" {
  description = "Id de la subred pública (LB y bastión)."
  value       = aws_subnet.publica.id
}

output "subredes_app" {
  description = "Mapa zona => { id, cidr } de la subred privada de aplicación."
  value       = { for z, s in aws_subnet.app : z => { id = s.id, cidr = s.cidr_block } }
}

output "subredes_datos" {
  description = "Mapa zona => id de subred de datos (sin Internet)."
  value       = { for z, s in aws_subnet.datos : z => s.id }
}

output "grupos_seguridad" {
  description = "Ids de los grupos de seguridad por rol."
  value = {
    lb      = aws_security_group.lb.id
    bastion = aws_security_group.bastion.id
    app     = aws_security_group.app.id
    datos   = aws_security_group.datos.id
  }
}
