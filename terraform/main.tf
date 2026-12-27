data "aws_caller_identity" "current" {}

locals {
  # The CI roles are created in bootstrap/.
  ci_role_arn_prefix = "arn:aws:iam::${data.aws_caller_identity.current.account_id}:role/${var.environment}-github"
}

# The network is created in bootstrap/.
data "aws_subnets" "private" {
  filter {
    name   = "tag:Name"
    values = ["${var.environment}-health-check-private-*"]
  }
}

data "aws_security_group" "function" {
  name = "${var.environment}-health-check-function"
}

module "database" {
  source = "./modules/database"

  environment         = var.environment
  deletion_protection = var.deletion_protection
  deploy_role_arn     = "${local.ci_role_arn_prefix}-deploy-role"
  plan_role_arn       = "${local.ci_role_arn_prefix}-plan-role"
}

module "function" {
  source = "./modules/function"

  environment              = var.environment
  package_dir              = "${path.root}/../lambda/build"
  permissions_boundary_arn = "arn:aws:iam::${data.aws_caller_identity.current.account_id}:policy/${var.environment}-health-check-function-boundary"
  subnet_ids               = data.aws_subnets.private.ids
  security_group_id        = data.aws_security_group.function.id
  table_name               = module.database.table_name
  table_arn                = module.database.table_arn
  table_key_arn            = module.database.key_arn
}

module "api" {
  source = "./modules/api"

  environment         = var.environment
  function_name       = module.function.function_name
  function_alias      = module.function.alias_name
  function_invoke_arn = module.function.alias_invoke_arn
}
