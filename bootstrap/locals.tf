locals {
  environments = toset(["staging", "prod"])

  # Immutable subject format: owner and repository names with their IDs.
  github_subject = "repo:hIImski@154964848/serverless-health-check-api@1508678591"

  function_arns      = { for env in local.environments : env => "arn:aws:lambda:${var.region}:${data.aws_caller_identity.current.account_id}:function:${env}-health-check-function" }
  function_log_arns  = { for env in local.environments : env => "arn:aws:logs:${var.region}:${data.aws_caller_identity.current.account_id}:log-group:${env}-health-check-function" }
  function_role_arns = { for env in local.environments : env => "arn:aws:iam::${data.aws_caller_identity.current.account_id}:role/${env}-health-check-function-role" }

  # API Gateway generates the IDs, so names cannot limit access. The policies use the Environment tag.
  api_collection_arns = [for type in ["restapis", "apikeys", "usageplans"] : "arn:aws:apigateway:${var.region}::/${type}"]
  api_resource_arns   = [for arn in local.api_collection_arns : "${arn}/*"]

  vpc_cidrs = {
    staging = "10.0.0.0/24"
    prod    = "10.0.1.0/24"
  }

  # two zones, so the lambda keeps working if one fails
  private_subnets = merge([
    for env in local.environments : {
      for index, zone in ["a", "b"] : "${env}-${zone}" => { environment = env, zone = zone, index = index }
    }
  ]...)

  # Lambda uses the role of the function to connect it to the VPC.
  network_interface_actions = [
    "ec2:AssignPrivateIpAddresses",
    "ec2:CreateNetworkInterface",
    "ec2:DeleteNetworkInterface",
    "ec2:DescribeNetworkInterfaces",
    "ec2:DescribeSubnets",
    "ec2:UnassignPrivateIpAddresses",
  ]
}
