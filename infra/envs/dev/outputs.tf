output "lb_ip" {
  description = "IP pública del balanceador. Uso: export LB=$(tofu output -raw lb_ip)"
  value       = module.compute.lb_ip_publica
}

output "bastion_ip" {
  description = "IP pública del bastión."
  value       = module.compute.bastion_ip_publica
}

output "nodos_app" {
  description = "Nodos de aplicación con su zona e IP privada."
  value       = module.compute.nodos_app
}

output "ssh_ejemplo" {
  description = "Cómo entrar a un nodo de aplicación a través del bastión."
  value       = "ssh-add ~/.ssh/logiandes && ssh -J deploy@${module.compute.bastion_ip_publica} deploy@<ip_privada_nodo>"
}
