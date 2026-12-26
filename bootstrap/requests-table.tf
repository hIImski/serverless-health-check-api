# CI permissions for the requests table and its KMS key.
# The key policy in terraform/modules/database gives the CI roles access to the key itself.

data "aws_iam_policy_document" "plan_requests_table" {
  for_each = local.environments

  statement {
    sid = "ReadTable"
    actions = [
      "dynamodb:DescribeContinuousBackups",
      "dynamodb:DescribeTable",
      "dynamodb:DescribeTimeToLive",
      "dynamodb:ListTagsOfResource",
    ]
    resources = ["arn:aws:dynamodb:${var.region}:${data.aws_caller_identity.current.account_id}:table/${each.key}-requests-db"]
  }

  # AWS does not support resource-level permissions for this action.
  statement {
    sid       = "ListKeyAliases"
    actions   = ["kms:ListAliases"]
    resources = ["*"]
  }
}

resource "aws_iam_role_policy" "plan_requests_table" {
  for_each = local.environments

  name   = "${each.key}-requests-table-read"
  role   = aws_iam_role.plan[each.key].id
  policy = data.aws_iam_policy_document.plan_requests_table[each.key].json
}

data "aws_iam_policy_document" "deploy_requests_table" {
  for_each = local.environments

  # No access to the items in the table.
  statement {
    sid = "ManageTable"
    actions = [
      "dynamodb:CreateTable",
      "dynamodb:DeleteTable",
      "dynamodb:DescribeContinuousBackups",
      "dynamodb:DescribeTable",
      "dynamodb:DescribeTimeToLive",
      "dynamodb:ListTagsOfResource",
      "dynamodb:TagResource",
      "dynamodb:UntagResource",
      "dynamodb:UpdateContinuousBackups",
      "dynamodb:UpdateTable",
    ]
    resources = ["arn:aws:dynamodb:${var.region}:${data.aws_caller_identity.current.account_id}:table/${each.key}-requests-db"]
  }

  # A new key has no ARN yet, so this action needs "*". The tag limits it to one environment.
  statement {
    sid       = "CreateKey"
    actions   = ["kms:CreateKey"]
    resources = ["*"]

    condition {
      test     = "StringEquals"
      variable = "aws:RequestTag/Environment"
      values   = [each.key]
    }
  }

  # Needed to create a key with tags.
  # IfExists skips the check when the tag is missing, because a new key has no tags yet.
  statement {
    sid       = "TagNewKey"
    actions   = ["kms:TagResource"]
    resources = ["arn:aws:kms:${var.region}:${data.aws_caller_identity.current.account_id}:key/*"]

    condition {
      test     = "StringEquals"
      variable = "aws:RequestTag/Environment"
      values   = [each.key]
    }

    condition {
      test     = "StringEqualsIfExists"
      variable = "aws:ResourceTag/Environment"
      values   = [each.key]
    }
  }

  # Alias changes need permission on both the alias (here) and the key (in the key policy).
  statement {
    sid = "ManageAlias"
    actions = [
      "kms:CreateAlias",
      "kms:DeleteAlias",
      "kms:UpdateAlias",
    ]
    resources = ["arn:aws:kms:${var.region}:${data.aws_caller_identity.current.account_id}:alias/${each.key}-requests-db"]
  }

  # AWS does not support resource-level permissions for this action.
  statement {
    sid       = "ListKeyAliases"
    actions   = ["kms:ListAliases"]
    resources = ["*"]
  }
}

resource "aws_iam_role_policy" "deploy_requests_table" {
  for_each = local.environments

  name   = "${each.key}-requests-table-manage"
  role   = aws_iam_role.deploy[each.key].id
  policy = data.aws_iam_policy_document.deploy_requests_table[each.key].json
}
