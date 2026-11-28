locals {
  name = "${var.project_name}-${var.environment}"
  common_tags = merge(var.tags, { Project = var.project_name, Environment = var.environment, ManagedBy = "OpenTofu" })
}
resource "aws_key_pair" "deploy" { key_name = "${local.name}-deploy"; public_key = var.ssh_public_key; tags = local.common_tags }

resource "aws_instance" "bastion" {
  ami                         = var.ami_id
  instance_type               = var.instance_type
  subnet_id                   = var.public_subnet_ids[0]
  vpc_security_group_ids      = [var.bastion_security_group_id]
  associate_public_ip_address = true
  key_name                    = aws_key_pair.deploy.key_name
  user_data = templatefile("${path.module}/cloud-init-bastion.yaml.tftpl", { ssh_public_key = trimspace(var.ssh_public_key) })
  metadata_options { http_endpoint = "enabled"; http_tokens = "required"; http_put_response_hop_limit = 1 }
  root_block_device { encrypted = true; volume_type = "gp3"; volume_size = 8; delete_on_termination = true }
  tags = merge(local.common_tags, { Name = "${local.name}-bastion", Role = "bastion" })
}

resource "aws_instance" "app" {
  for_each                    = { for i, subnet in var.app_subnet_ids : "node-${i+1}" => subnet }
  ami                         = var.ami_id
  instance_type               = var.instance_type
  subnet_id                   = each.value
  vpc_security_group_ids      = [var.app_security_group_id]
  associate_public_ip_address = false
  key_name                    = aws_key_pair.deploy.key_name
  user_data = templatefile("${path.module}/cloud-init-app.yaml.tftpl", { node_name = each.key, app_port = var.app_port, ssh_public_key = trimspace(var.ssh_public_key) })
  metadata_options { http_endpoint = "enabled"; http_tokens = "required"; http_put_response_hop_limit = 1 }
  root_block_device { encrypted = true; volume_type = "gp3"; volume_size = 8; delete_on_termination = true }
  tags = merge(local.common_tags, { Name = "${local.name}-${each.key}", Role = "application" })
}

resource "aws_lb" "this" {
  name               = substr("${local.name}-alb", 0, 32)
  internal           = false
  load_balancer_type = "application"
  security_groups    = [var.alb_security_group_id]
  subnets            = var.public_subnet_ids
  drop_invalid_header_fields = true
  tags = local.common_tags
}
resource "aws_lb_target_group" "app" {
  name_prefix = "lgnd-"
  port = var.app_port
  protocol = "HTTP"
  vpc_id = var.vpc_id
  target_type = "instance"
  deregistration_delay = 10
  health_check {
    enabled = true
    path = var.health_check.path
    port = "traffic-port"
    protocol = "HTTP"
    matcher = "200"
    interval = var.health_check.interval
    timeout = var.health_check.timeout
    healthy_threshold = var.health_check.healthy_threshold
    unhealthy_threshold = var.health_check.unhealthy_threshold
  }
  lifecycle { create_before_destroy = true }
  tags = local.common_tags
}
resource "aws_lb_target_group_attachment" "app" {
  for_each         = aws_instance.app
  target_group_arn = aws_lb_target_group.app.arn
  target_id        = each.value.id
  port             = var.app_port
}
resource "aws_lb_listener" "http" {
  load_balancer_arn = aws_lb.this.arn
  port = 80
  protocol = "HTTP"
  default_action { type = "forward"; target_group_arn = aws_lb_target_group.app.arn }
  tags = local.common_tags
}
