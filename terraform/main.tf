data "aws_caller_identity" "current" {}

locals {
  # The CI roles are created in bootstrap/.
  ci_role_arn_prefix = "arn:aws:iam::${data.aws_caller_identity.current.account_id}:role/${var.environment}-github"
}

module "database" {
  source = "./modules/database"

  environment         = var.environment
  deletion_protection = var.deletion_protection
  deploy_role_arn     = "${local.ci_role_arn_prefix}-deploy-role"
  plan_role_arn       = "${local.ci_role_arn_prefix}-plan-role"
}
