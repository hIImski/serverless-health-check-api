locals {
  name    = "${var.environment}-health-check-api"
  methods = toset(["GET", "POST"])
}

resource "aws_api_gateway_rest_api" "this" {
  name        = local.name
  description = "Health check endpoint for ${var.environment}"

  endpoint_configuration {
    types = ["REGIONAL"]
  }

  lifecycle {
    create_before_destroy = true
  }
}

resource "aws_api_gateway_resource" "health" {
  rest_api_id = aws_api_gateway_rest_api.this.id
  parent_id   = aws_api_gateway_rest_api.this.root_resource_id
  path_part   = "health"
}

resource "aws_api_gateway_method" "health" {
  # checkov:skip=CKV2_AWS_53:lambda checks the payload

  for_each = local.methods

  rest_api_id      = aws_api_gateway_rest_api.this.id
  resource_id      = aws_api_gateway_resource.health.id
  http_method      = each.key
  authorization    = "NONE"
  api_key_required = true
}

resource "aws_api_gateway_integration" "health" {
  for_each = local.methods

  rest_api_id = aws_api_gateway_rest_api.this.id
  resource_id = aws_api_gateway_resource.health.id
  http_method = aws_api_gateway_method.health[each.key].http_method
  type        = "AWS_PROXY"
  uri         = var.function_invoke_arn

  # lambdas can only be invoked with POST
  integration_http_method = "POST"
}

resource "aws_lambda_permission" "api" {
  for_each = local.methods

  statement_id  = "${local.name}-${each.key}"
  action        = "lambda:InvokeFunction"
  function_name = var.function_name
  qualifier     = var.function_alias
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${aws_api_gateway_rest_api.this.execution_arn}/${var.environment}/${each.key}/health"
}

resource "aws_api_gateway_deployment" "this" {
  rest_api_id = aws_api_gateway_rest_api.this.id

  # changes go live only with a new deployment, so each change of this file makes one
  triggers = {
    redeploy = filesha256("${path.module}/main.tf")
  }

  depends_on = [aws_api_gateway_integration.health]

  lifecycle {
    create_before_destroy = true
  }
}

resource "aws_api_gateway_stage" "this" {
  # checkov:skip=CKV_AWS_73:x-ray not needed for one function
  # checkov:skip=CKV_AWS_76:needs an account-wide logging role, lambda already logs each request it gets
  # checkov:skip=CKV_AWS_120:every request must reach lambda, so no cache
  # checkov:skip=CKV2_AWS_4:needs an account-wide logging role, lambda already logs each request it gets
  # checkov:skip=CKV2_AWS_29:WAF adds monthly cost, API key and throttling are enough here
  # checkov:skip=CKV2_AWS_51:client certificates are for http backends, here the backend is lambda

  rest_api_id   = aws_api_gateway_rest_api.this.id
  deployment_id = aws_api_gateway_deployment.this.id
  stage_name    = var.environment
}

resource "aws_api_gateway_method_settings" "throttling" {
  # checkov:skip=CKV_AWS_225:every request must reach lambda, so no cache

  rest_api_id = aws_api_gateway_rest_api.this.id
  stage_name  = aws_api_gateway_stage.this.stage_name
  method_path = "*/*"

  # the account can run only 10 lambdas at once
  settings {
    throttling_rate_limit  = 5
    throttling_burst_limit = 10
  }
}

resource "aws_api_gateway_api_key" "this" {
  name = "${var.environment}-health-check-api-key"
}

# an API key works only through a usage plan
resource "aws_api_gateway_usage_plan" "this" {
  name = "${var.environment}-health-check-usage-plan"

  api_stages {
    api_id = aws_api_gateway_rest_api.this.id
    stage  = aws_api_gateway_stage.this.stage_name
  }
}

resource "aws_api_gateway_usage_plan_key" "this" {
  key_id        = aws_api_gateway_api_key.this.id
  key_type      = "API_KEY"
  usage_plan_id = aws_api_gateway_usage_plan.this.id
}
