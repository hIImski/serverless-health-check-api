# CI permissions for the health check Lambda, its role and its log group.

# Permissions boundary: the most that a role created by CI can ever do.
# The role also needs its own policy. A permission works only if both allow it.
data "aws_iam_policy_document" "function_boundary" {
  # checkov:skip=CKV_AWS_111:lambda needs "*" to connect to the vpc, the deny below blocks these actions for the code

  for_each = local.environments

  statement {
    sid       = "WriteLogs"
    actions   = ["logs:CreateLogStream", "logs:PutLogEvents"]
    resources = ["${local.function_log_arns[each.key]}:log-stream:*"]
  }

  statement {
    sid       = "SaveRequests"
    actions   = ["dynamodb:PutItem"]
    resources = ["arn:aws:dynamodb:${var.region}:${data.aws_caller_identity.current.account_id}:table/${each.key}-requests-db"]
  }

  # The key ARN is not known here. The policy of the role names the exact key.
  statement {
    sid       = "UseKeyThroughDynamoDB"
    actions   = ["kms:Decrypt"]
    resources = ["arn:aws:kms:${var.region}:${data.aws_caller_identity.current.account_id}:key/*"]

    condition {
      test     = "StringEquals"
      variable = "kms:ViaService"
      values   = ["dynamodb.${var.region}.amazonaws.com"]
    }
  }

  statement {
    sid       = "ConnectToVpc"
    actions   = local.network_interface_actions
    resources = ["*"]
  }

  statement {
    sid       = "DenyNetworkChangesFromCode"
    effect    = "Deny"
    actions   = local.network_interface_actions
    resources = ["*"]

    condition {
      test     = "ArnEquals"
      variable = "lambda:SourceFunctionArn"
      values   = [local.function_arns[each.key]]
    }
  }
}

resource "aws_iam_policy" "function_boundary" {
  for_each = local.environments

  name        = "${each.key}-health-check-function-boundary"
  description = "Permissions boundary for the ${each.key} Lambda role"
  policy      = data.aws_iam_policy_document.function_boundary[each.key].json

  tags = {
    Environment = each.key
  }
}

data "aws_iam_policy_document" "plan_function" {
  for_each = local.environments

  statement {
    sid = "ReadFunction"
    actions = [
      "lambda:GetAlias",
      "lambda:GetFunction",
      "lambda:GetFunctionCodeSigningConfig",
      "lambda:GetFunctionConfiguration",
      "lambda:ListTags",
      "lambda:ListVersionsByFunction",
    ]
    resources = [local.function_arns[each.key], "${local.function_arns[each.key]}:*"]
  }

  statement {
    sid = "ReadFunctionRole"
    actions = [
      "iam:GetRole",
      "iam:GetRolePolicy",
      "iam:ListAttachedRolePolicies",
      "iam:ListRolePolicies",
    ]
    resources = [local.function_role_arns[each.key]]
  }

  # AWS does not support resource-level permissions for these actions
  statement {
    sid       = "FindNetwork"
    actions   = ["ec2:DescribeSecurityGroups", "ec2:DescribeSubnets"]
    resources = ["*"]
  }

  statement {
    sid       = "ReadLogGroupTags"
    actions   = ["logs:ListTagsForResource"]
    resources = [local.function_log_arns[each.key]]
  }

  # AWS does not support resource-level permissions for this action.
  statement {
    sid       = "ListLogGroups"
    actions   = ["logs:DescribeLogGroups"]
    resources = ["*"]
  }
}

resource "aws_iam_role_policy" "plan_function" {
  for_each = local.environments

  name   = "${each.key}-health-check-function-read"
  role   = aws_iam_role.plan[each.key].id
  policy = data.aws_iam_policy_document.plan_function[each.key].json
}

data "aws_iam_policy_document" "deploy_function" {
  for_each = local.environments

  # ":*" covers the versions and aliases of this function.
  statement {
    sid = "ManageFunction"
    actions = [
      "lambda:CreateAlias",
      "lambda:CreateFunction",
      "lambda:DeleteAlias",
      "lambda:DeleteFunction",
      "lambda:GetAlias",
      "lambda:GetFunction",
      "lambda:GetFunctionCodeSigningConfig",
      "lambda:GetFunctionConfiguration",
      "lambda:ListTags",
      "lambda:ListVersionsByFunction",
      "lambda:PublishVersion",
      "lambda:TagResource",
      "lambda:UpdateAlias",
      "lambda:UpdateFunctionCode",
      "lambda:UpdateFunctionConfiguration",
    ]
    resources = [local.function_arns[each.key], "${local.function_arns[each.key]}:*"]
  }

  # CI can change what the role does only while the role has the boundary.
  # CI has no permission to remove the boundary or to change its policy.
  statement {
    sid = "ManageFunctionRoleWithBoundary"
    actions = [
      "iam:CreateRole",
      "iam:DeleteRolePolicy",
      "iam:PutRolePolicy",
    ]
    resources = [local.function_role_arns[each.key]]

    condition {
      test     = "StringEquals"
      variable = "iam:PermissionsBoundary"
      values   = [aws_iam_policy.function_boundary[each.key].arn]
    }
  }

  statement {
    sid = "ManageFunctionRole"
    actions = [
      "iam:DeleteRole",
      "iam:GetRole",
      "iam:GetRolePolicy",
      "iam:ListAttachedRolePolicies",
      "iam:ListInstanceProfilesForRole",
      "iam:ListRolePolicies",
      "iam:TagRole",
    ]
    resources = [local.function_role_arns[each.key]]
  }

  # CI can give this role to Lambda and to no other service.
  statement {
    sid       = "PassFunctionRole"
    actions   = ["iam:PassRole"]
    resources = [local.function_role_arns[each.key]]

    condition {
      test     = "StringEquals"
      variable = "iam:PassedToService"
      values   = ["lambda.amazonaws.com"]
    }
  }

  # AWS does not support resource-level permissions for these actions.
  statement {
    sid       = "FindNetwork"
    actions   = ["ec2:DescribeSecurityGroups", "ec2:DescribeSubnets", "ec2:DescribeVpcs"]
    resources = ["*"]
  }

  statement {
    sid       = "CheckNetwork"
    actions   = ["ec2:GetSecurityGroupsForVpc"]
    resources = [aws_vpc.this[each.key].arn]
  }

  # No access to the log messages.
  statement {
    sid = "ManageLogGroup"
    actions = [
      "logs:CreateLogGroup",
      "logs:DeleteLogGroup",
      "logs:ListTagsForResource",
      "logs:PutRetentionPolicy",
      "logs:TagResource",
    ]
    # creating a log group with tags is denied without ":*"
    resources = [local.function_log_arns[each.key], "${local.function_log_arns[each.key]}:*"]
  }

  # AWS does not support resource-level permissions for this action.
  statement {
    sid       = "ListLogGroups"
    actions   = ["logs:DescribeLogGroups"]
    resources = ["*"]
  }
}

resource "aws_iam_role_policy" "deploy_function" {
  for_each = local.environments

  name   = "${each.key}-health-check-function-manage"
  role   = aws_iam_role.deploy[each.key].id
  policy = data.aws_iam_policy_document.deploy_function[each.key].json
}
