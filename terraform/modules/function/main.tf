locals {
  name = "${var.environment}-health-check-function"
}

data "aws_region" "current" {}

data "aws_iam_policy_document" "trust" {
  statement {
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["lambda.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "this" {
  name                 = "${local.name}-role"
  description          = "Lets the ${local.name} write its logs and save requests"
  assume_role_policy   = data.aws_iam_policy_document.trust.json
  permissions_boundary = var.permissions_boundary_arn
}

data "aws_iam_policy_document" "permissions" {
  # checkov:skip=CKV_AWS_111:lambda needs "*" to connect to the vpc, the boundary denies these actions for the code
  # checkov:skip=CKV_AWS_356:lambda needs "*" to connect to the vpc, the boundary denies these actions for the code

  # Lambda creates a log stream for each instance of the function, so the stream names are not known.
  statement {
    sid       = "WriteLogs"
    actions   = ["logs:CreateLogStream", "logs:PutLogEvents"]
    resources = ["${aws_cloudwatch_log_group.this.arn}:log-stream:*"]
  }

  statement {
    sid       = "SaveRequests"
    actions   = ["dynamodb:PutItem"]
    resources = [var.table_arn]
  }

  # DynamoDB uses this permission to read the encrypted table key. The function cannot call KMS itself.
  statement {
    sid       = "UseKeyThroughDynamoDB"
    actions   = ["kms:Decrypt"]
    resources = [var.table_key_arn]

    condition {
      test     = "StringEquals"
      variable = "kms:ViaService"
      values   = ["dynamodb.${data.aws_region.current.region}.amazonaws.com"]
    }
  }

  # aws needs these to connect the lambda to the vpc
  # the code runs with the same role, so the boundary denies them there
  statement {
    sid = "ConnectToVpc"
    actions = [
      "ec2:AssignPrivateIpAddresses",
      "ec2:CreateNetworkInterface",
      "ec2:DeleteNetworkInterface",
      "ec2:DescribeNetworkInterfaces",
      "ec2:DescribeSubnets",
      "ec2:UnassignPrivateIpAddresses",
    ]
    resources = ["*"]
  }
}

resource "aws_iam_role_policy" "this" {
  name   = local.name
  role   = aws_iam_role.this.id
  policy = data.aws_iam_policy_document.permissions.json
}

resource "aws_cloudwatch_log_group" "this" {
  # checkov:skip=CKV_AWS_158:CloudWatch encrypts the logs with an AWS key. Customer managed keys are only for the requests table.

  name              = local.name
  retention_in_days = 365
}

data "archive_file" "package" {
  type        = "zip"
  source_dir  = var.package_dir
  output_path = "${var.package_dir}.zip"

  output_file_mode = "0644"
  excludes         = ["bin/**", "**/RECORD", "**/__pycache__/**"]
}

# iam needs time to apply a new policy, without the pause lambda can't connect to the vpc
resource "terraform_data" "wait_for_policy" {
  triggers_replace = aws_iam_role_policy.this.policy

  provisioner "local-exec" {
    command = "sleep 60"
  }
}

resource "aws_lambda_function" "this" {
  # checkov:skip=CKV_AWS_50:x-ray needs wildcard perms, logs are enough for one function
  # checkov:skip=CKV_AWS_115:account limit is only 10 concurrent runs, nothing left to reserve
  # checkov:skip=CKV_AWS_116:DLQ not needed
  # checkov:skip=CKV_AWS_173:no secrets are passed to lambda
  # checkov:skip=CKV_AWS_272:pipeline installs the dependencies with locked hashes and only it deploys the code

  function_name = local.name
  description   = "Logs health check requests and saves them to DynamoDB"
  role          = aws_iam_role.this.arn

  filename         = data.archive_file.package.output_path
  source_code_hash = data.archive_file.package.output_base64sha256
  handler          = "health_check.handler"
  runtime          = "python3.14"
  architectures    = ["arm64"]
  memory_size      = 256
  timeout          = 10

  # Each change of the code or the settings publishes a new version.
  publish = true

  vpc_config {
    subnet_ids         = var.subnet_ids
    security_group_ids = [var.security_group_id]
  }

  environment {
    variables = {
      TABLE_NAME = var.table_name
    }
  }

  logging_config {
    log_format = "Text"
    log_group  = aws_cloudwatch_log_group.this.name
  }

  depends_on = [aws_iam_role_policy.this, terraform_data.wait_for_policy]
}

# Callers use the alias, so they always get a published version.
resource "aws_lambda_alias" "live" {
  name             = "live"
  description      = "The version that receives the requests"
  function_name    = aws_lambda_function.this.function_name
  function_version = aws_lambda_function.this.version
}
