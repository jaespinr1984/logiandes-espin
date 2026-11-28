output "load_balancer_url" { value = module.compute.load_balancer_url }
output "bastion_public_ip" { value = module.compute.bastion_public_ip }
output "app_private_ips" { value = module.compute.app_private_ips }
output "app_instance_ids" { value = module.compute.app_instance_ids }
