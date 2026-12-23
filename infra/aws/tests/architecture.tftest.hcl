mock_provider "aws" {
  mock_data "aws_availability_zones" {
    defaults = { names = ["us-east-1a", "us-east-1b"] }
  }
  mock_data "aws_partition" {
    defaults = { partition = "aws" }
  }
  mock_resource "aws_db_instance" {
    defaults = { master_user_secret = [{ secret_arn = "arn:aws:secretsmanager:us-east-1:123456789012:secret:fixture" }] }
  }
}
run "three_tier_plan" {
  command = plan
  variables {
    certificate_arn = "arn:aws:acm:us-east-1:123456789012:certificate/f518de57-424b-4cf1-a881-174272dcde1d"
    ingress_cidr    = "203.0.113.0/24"
    app_image       = "example.invalid/demo:fixture"
  }

  assert {
    condition     = length(aws_subnet.tier) == 6 && alltrue([for subnet in aws_subnet.tier : !subnet.map_public_ip_on_launch])
    error_message = "Expected three two-AZ subnet tiers without automatic instance public IPs."
  }
  assert {
    condition     = !aws_db_instance.data.publicly_accessible && aws_db_instance.data.storage_encrypted && aws_db_instance.data.manage_master_user_password && aws_db_instance.data.deletion_protection
    error_message = "RDS must be private, encrypted, protected from deletion, and use a managed secret."
  }
  assert {
    condition     = !aws_ecs_service.app.network_configuration[0].assign_public_ip && aws_lb_listener.https.port == 443
    error_message = "Only the HTTPS edge should be exposed."
  }
  assert {
    condition     = toset(keys(aws_vpc_security_group_ingress_rule.tier)) == toset(["proxy", "postgres"]) && aws_vpc_security_group_ingress_rule.tier["postgres"].from_port == 5432
    error_message = "Expected only the proxy and PostgreSQL flows between tiers."
  }
}
