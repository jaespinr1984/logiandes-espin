output "load_balancer_dns" { description = "DNS público del ALB."; value = aws_lb.this.dns_name }
output "load_balancer_url" { description = "URL HTTP de prueba."; value = "http://${aws_lb.this.dns_name}" }
output "bastion_public_ip" { description = "IP pública del bastión."; value = aws_instance.bastion.public_ip }
output "app_private_ips" { description = "IP privada de cada nodo."; value = { for k, v in aws_instance.app : k => v.private_ip } }
output "app_instance_ids" { description = "ID EC2 de cada nodo para pruebas de falla."; value = { for k, v in aws_instance.app : k => v.id } }
output "target_group_arn" { value = aws_lb_target_group.app.arn }
