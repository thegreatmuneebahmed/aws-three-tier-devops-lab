terraform {
  required_version = ">= 1.7, < 2.0"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }
}
provider "aws" {
  region = var.region
  default_tags {
    tags = { Project = "aws-three-tier" }
  }
}
variable "region" {
  type    = string
  default = "us-east-1"
}
variable "certificate_arn" {
  description = "ACM certificate in the deployment region for the public DNS name."
  type        = string
}
variable "app_image" {
  description = "Pullable application image built from app/Dockerfile, pinned by digest in real use."
  type        = string
}
variable "ingress_cidr" {
  description = "IPv4 CIDR allowed to reach the HTTPS listener."
  type        = string
}
variable "postgres_version" {
  type    = string
  default = "16"
}
data "aws_availability_zones" "available" {
  state = "available"
}
locals {
  zones = slice(data.aws_availability_zones.available.names, 0, 2)
  tiers = { edge = 0, app = 10, data = 20 }
  subnets = merge([
    for tier, start in local.tiers : {
      for index, zone in local.zones : "${tier}-${index}" => {
        tier = tier
        zone = zone
        cidr = cidrsubnet(aws_vpc.main.cidr_block, 8, start + index)
      }
    }
  ]...)
}
resource "aws_vpc" "main" {
  cidr_block           = "10.0.0.0/16"
  enable_dns_hostnames = true
  enable_dns_support   = true
}
resource "aws_subnet" "tier" {
  for_each                = local.subnets
  vpc_id                  = aws_vpc.main.id
  availability_zone       = each.value.zone
  cidr_block              = each.value.cidr
  map_public_ip_on_launch = false
  tags                    = { Tier = each.value.tier }
}
resource "aws_internet_gateway" "main" {
  vpc_id = aws_vpc.main.id
}
resource "aws_eip" "nat" {
  domain     = "vpc"
  depends_on = [aws_internet_gateway.main]
}
resource "aws_nat_gateway" "app" {
  allocation_id = aws_eip.nat.id
  subnet_id     = aws_subnet.tier["edge-0"].id
}
resource "aws_route_table" "tier" {
  for_each = local.tiers
  vpc_id   = aws_vpc.main.id
  tags     = { Tier = each.key }
}
resource "aws_route" "edge" {
  route_table_id         = aws_route_table.tier["edge"].id
  destination_cidr_block = "0.0.0.0/0"
  gateway_id             = aws_internet_gateway.main.id
}
resource "aws_route" "app" {
  route_table_id         = aws_route_table.tier["app"].id
  destination_cidr_block = "0.0.0.0/0"
  nat_gateway_id         = aws_nat_gateway.app.id
}
resource "aws_route_table_association" "tier" {
  for_each       = local.subnets
  subnet_id      = aws_subnet.tier[each.key].id
  route_table_id = aws_route_table.tier[each.value.tier].id
}
resource "aws_security_group" "tier" {
  for_each    = local.tiers
  name_prefix = "three-tier-${each.key}-"
  description = "Security boundary for the ${each.key} tier"
  vpc_id      = aws_vpc.main.id
}
resource "aws_vpc_security_group_ingress_rule" "https" {
  security_group_id = aws_security_group.tier["edge"].id
  cidr_ipv4         = var.ingress_cidr
  from_port         = 443
  to_port           = 443
  ip_protocol       = "tcp"
}
locals {
  flows = {
    proxy    = { from = "edge", to = "app", port = 8080 }
    postgres = { from = "app", to = "data", port = 5432 }
  }
}
resource "aws_vpc_security_group_ingress_rule" "tier" {
  for_each                     = local.flows
  security_group_id            = aws_security_group.tier[each.value.to].id
  referenced_security_group_id = aws_security_group.tier[each.value.from].id
  from_port                    = each.value.port
  to_port                      = each.value.port
  ip_protocol                  = "tcp"
}
resource "aws_vpc_security_group_egress_rule" "tier" {
  for_each                     = local.flows
  security_group_id            = aws_security_group.tier[each.value.from].id
  referenced_security_group_id = aws_security_group.tier[each.value.to].id
  from_port                    = each.value.port
  to_port                      = each.value.port
  ip_protocol                  = "tcp"
}
resource "aws_vpc_security_group_egress_rule" "app_https" {
  security_group_id = aws_security_group.tier["app"].id
  cidr_ipv4         = "0.0.0.0/0"
  from_port         = 443
  to_port           = 443
  ip_protocol       = "tcp"
}
resource "aws_db_subnet_group" "data" {
  name_prefix = "three-tier-"
  subnet_ids  = [for key, subnet in aws_subnet.tier : subnet.id if local.subnets[key].tier == "data"]
}
resource "aws_db_instance" "data" {
  identifier_prefix           = "three-tier-"
  engine                      = "postgres"
  engine_version              = var.postgres_version
  instance_class              = "db.t4g.micro"
  allocated_storage           = 20
  storage_type                = "gp3"
  storage_encrypted           = true
  db_name                     = "demo"
  username                    = "demo_admin"
  manage_master_user_password = true
  db_subnet_group_name        = aws_db_subnet_group.data.name
  vpc_security_group_ids      = [aws_security_group.tier["data"].id]
  publicly_accessible         = false
  backup_retention_period     = 7
  deletion_protection         = true
  final_snapshot_identifier   = "three-tier-final-${aws_db_subnet_group.data.name}"
}
resource "aws_lb" "edge" {
  name_prefix                = "tier-"
  internal                   = false
  load_balancer_type         = "application"
  security_groups            = [aws_security_group.tier["edge"].id]
  subnets                    = [for key, subnet in aws_subnet.tier : subnet.id if local.subnets[key].tier == "edge"]
  drop_invalid_header_fields = true
}
resource "aws_lb_target_group" "app" {
  name_prefix = "tier-"
  port        = 8080
  protocol    = "HTTP"
  target_type = "ip"
  vpc_id      = aws_vpc.main.id
  health_check {
    path = "/ready"
  }
}
resource "aws_lb_listener" "https" {
  load_balancer_arn = aws_lb.edge.arn
  port              = 443
  protocol          = "HTTPS"
  ssl_policy        = "ELBSecurityPolicy-TLS13-1-2-2021-06"
  certificate_arn   = var.certificate_arn
  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.app.arn
  }
}
data "aws_partition" "current" {}
resource "aws_iam_role" "execution" {
  name_prefix = "three-tier-ecs-"
  assume_role_policy = jsonencode({
    Version   = "2012-10-17"
    Statement = [{ Effect = "Allow", Action = "sts:AssumeRole", Principal = { Service = "ecs-tasks.amazonaws.com" } }]
  })
}
resource "aws_iam_role_policy_attachment" "execution" {
  role       = aws_iam_role.execution.name
  policy_arn = "arn:${data.aws_partition.current.partition}:iam::aws:policy/service-role/AmazonECSTaskExecutionRolePolicy"
}
resource "aws_iam_role_policy" "database_secret" {
  role = aws_iam_role.execution.id
  policy = jsonencode({
    Version   = "2012-10-17"
    Statement = [{ Effect = "Allow", Action = "secretsmanager:GetSecretValue", Resource = aws_db_instance.data.master_user_secret[0].secret_arn }]
  })
}
resource "aws_cloudwatch_log_group" "app" {
  name_prefix       = "/ecs/three-tier-"
  retention_in_days = 14
}
resource "aws_ecs_cluster" "app" {
  name = "three-tier-app"
}
resource "aws_ecs_task_definition" "app" {
  family                   = "three-tier-app"
  requires_compatibilities = ["FARGATE"]
  network_mode             = "awsvpc"
  cpu                      = 256
  memory                   = 512
  execution_role_arn       = aws_iam_role.execution.arn
  container_definitions = jsonencode([{
    name         = "app"
    image        = var.app_image
    essential    = true
    portMappings = [{ containerPort = 8080, protocol = "tcp" }]
    environment = [
      { name = "DB_HOST", value = aws_db_instance.data.address },
      { name = "DB_NAME", value = aws_db_instance.data.db_name },
      { name = "DB_SSLMODE", value = "verify-full" },
      { name = "PGSSLROOTCERT", value = "/app/rds-ca-bundle.pem" }
    ]
    secrets = [{ name = "DATABASE_SECRET", valueFrom = aws_db_instance.data.master_user_secret[0].secret_arn }]
    logConfiguration = {
      logDriver = "awslogs"
      options = {
        awslogs-group         = aws_cloudwatch_log_group.app.name
        awslogs-region        = var.region
        awslogs-stream-prefix = "app"
      }
    }
  }])
}
resource "aws_ecs_service" "app" {
  name                              = "three-tier-app"
  cluster                           = aws_ecs_cluster.app.id
  task_definition                   = aws_ecs_task_definition.app.arn
  launch_type                       = "FARGATE"
  desired_count                     = 2
  health_check_grace_period_seconds = 60
  deployment_circuit_breaker {
    enable   = true
    rollback = true
  }
  network_configuration {
    subnets          = [for key, subnet in aws_subnet.tier : subnet.id if local.subnets[key].tier == "app"]
    security_groups  = [aws_security_group.tier["app"].id]
    assign_public_ip = false
  }
  load_balancer {
    target_group_arn = aws_lb_target_group.app.arn
    container_name   = "app"
    container_port   = 8080
  }
  depends_on = [aws_lb_listener.https, aws_iam_role_policy_attachment.execution, aws_iam_role_policy.database_secret, aws_route.app, aws_route_table_association.tier]
}
output "load_balancer_dns" {
  value = aws_lb.edge.dns_name
}
