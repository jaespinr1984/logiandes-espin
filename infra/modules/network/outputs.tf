output "vpc_id" { description = "ID de la VPC."; value = aws_vpc.this.id }
output "public_subnet_ids" { description = "Subredes públicas para ALB y bastión."; value = [for s in aws_subnet.public : s.id] }
output "app_subnet_ids" { description = "Subredes privadas de aplicación, una por zona."; value = [for s in aws_subnet.app : s.id] }
output "data_subnet_id" { description = "Subred privada de datos sin ruta a Internet."; value = aws_subnet.data.id }
output "alb_security_group_id" { value = aws_security_group.alb.id }
output "bastion_security_group_id" { value = aws_security_group.bastion.id }
output "app_security_group_id" { value = aws_security_group.app.id }
output "data_security_group_id" { value = aws_security_group.data.id }
