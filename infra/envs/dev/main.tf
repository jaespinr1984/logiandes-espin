data "aws_ami" "ubuntu" {
  most_recent = true
  owners      = ["099720109477"]
  filter { name = "name"; values = ["ubuntu/images/hvm-ssd-gp3/ubuntu-noble-24.04-amd64-server-*"] }
  filter { name = "virtualization-type"; values = ["hvm"] }
}

module "network" {
  source             = "../../modules/network"
  project_name       = "logiandes"
  environment        = "dev"
  vpc_cidr           = "10.0.0.0/16"
  availability_zones = var.availability_zones
  admin_cidr         = var.admin_cidr
}
module "compute" {
  source                    = "../../modules/compute"
  project_name              = "logiandes"
  environment               = "dev"
  vpc_id                    = module.network.vpc_id
  public_subnet_ids         = module.network.public_subnet_ids
  app_subnet_ids            = module.network.app_subnet_ids
  alb_security_group_id     = module.network.alb_security_group_id
  bastion_security_group_id = module.network.bastion_security_group_id
  app_security_group_id     = module.network.app_security_group_id
  ami_id                    = data.aws_ami.ubuntu.id
  instance_type             = var.instance_type
  ssh_public_key            = file(pathexpand(var.ssh_public_key_path))
  health_check = { path="/healthz", interval=10, timeout=5, healthy_threshold=2, unhealthy_threshold=2 }
}
resource "aws_budgets_budget" "monthly" {
  name         = "logiandes-dev-monthly"
  budget_type  = "COST"
  limit_amount = tostring(var.monthly_budget_usd)
  limit_unit   = "USD"
  time_unit    = "MONTHLY"
  notification {
    comparison_operator        = "GREATER_THAN"
    threshold                  = 80
    threshold_type             = "PERCENTAGE"
    notification_type          = "FORECASTED"
    subscriber_email_addresses = [var.budget_email]
  }
}
