locals {
  environments = toset(["staging", "prod"])

  # Immutable subject format: owner and repository names with their IDs.
  github_subject = "repo:hIImski@154964848/serverless-health-check-api@1508678591"

  function_arns      = { for env in local.environments : env => "arn:aws:lambda:${var.region}:${data.aws_caller_identity.current.account_id}:function:${env}-health-check-function" }
  function_log_arns  = { for env in local.environments : env => "arn:aws:logs:${var.region}:${data.aws_caller_identity.current.account_id}:log-group:${env}-health-check-function" }
  function_role_arns = { for env in local.environments : env => "arn:aws:iam::${data.aws_caller_identity.current.account_id}:role/${env}-health-check-function-role" }
}
