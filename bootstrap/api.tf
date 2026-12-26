# CI permissions for the REST API, its API key and its usage plan.

data "aws_iam_policy_document" "plan_api" {
  for_each = local.environments

  # includes the value of the API key, terraform reads it on every plan
  statement {
    sid       = "ReadApi"
    actions   = ["apigateway:GET"]
    resources = local.api_resource_arns

    condition {
      test     = "StringEquals"
      variable = "aws:ResourceTag/Environment"
      values   = [each.key]
    }
  }

  statement {
    sid       = "ReadFunctionPolicy"
    actions   = ["lambda:GetPolicy"]
    resources = ["${local.function_arns[each.key]}:live"]
  }
}

resource "aws_iam_role_policy" "plan_api" {
  for_each = local.environments

  name   = "${each.key}-health-check-api-read"
  role   = aws_iam_role.plan[each.key].id
  policy = data.aws_iam_policy_document.plan_api[each.key].json
}

data "aws_iam_policy_document" "deploy_api" {
  for_each = local.environments

  # new resources must have the tag of this environment
  statement {
    sid       = "CreateApi"
    actions   = ["apigateway:POST"]
    resources = local.api_collection_arns

    condition {
      test     = "StringEquals"
      variable = "aws:RequestTag/Environment"
      values   = [each.key]
    }
  }

  # CI can tag only the things it creates, not the ones that already exist
  # otherwise staging could change prod's tag to "staging" and take over its API
  statement {
    sid     = "TagNewApi"
    actions = ["apigateway:PUT"]
    resources = [
      # new API, key or usage plan: no ID yet, so AWS sends "*" as the ID, and &{*} means exactly that character
      "arn:aws:apigateway:${var.region}::/tags/*%2F&{*}",
      # new stage: AWS sends its name (%2F is "/")
      "arn:aws:apigateway:${var.region}::/tags/*%2Fstages%2F${each.key}",
    ]

    condition {
      test     = "StringEquals"
      variable = "aws:RequestTag/Environment"
      values   = [each.key]
    }
  }

  statement {
    sid = "ManageApi"
    actions = [
      "apigateway:DELETE",
      "apigateway:GET",
      "apigateway:PATCH",
      "apigateway:POST",
      "apigateway:PUT",
    ]
    resources = local.api_resource_arns

    condition {
      test     = "StringEquals"
      variable = "aws:ResourceTag/Environment"
      values   = [each.key]
    }
  }

  # after a delete terraform checks that the API is gone, and a deleted API has no tag
  # IfExists allows a missing tag, but not the tag of the other environment
  # IDs have 10 characters, so this does not match anything inside an API
  statement {
    sid       = "ConfirmApiDeleted"
    actions   = ["apigateway:GET"]
    resources = ["arn:aws:apigateway:${var.region}::/restapis/??????????"]

    condition {
      test     = "StringEqualsIfExists"
      variable = "aws:ResourceTag/Environment"
      values   = [each.key]
    }
  }

  # CI can let only API Gateway call the function
  statement {
    sid       = "LetApiCallFunction"
    actions   = ["lambda:AddPermission", "lambda:RemovePermission"]
    resources = ["${local.function_arns[each.key]}:live"]

    condition {
      test     = "StringEquals"
      variable = "lambda:Principal"
      values   = ["apigateway.amazonaws.com"]
    }
  }

  statement {
    sid       = "ReadFunctionPolicy"
    actions   = ["lambda:GetPolicy"]
    resources = ["${local.function_arns[each.key]}:live"]
  }
}

resource "aws_iam_role_policy" "deploy_api" {
  for_each = local.environments

  name   = "${each.key}-health-check-api-manage"
  role   = aws_iam_role.deploy[each.key].id
  policy = data.aws_iam_policy_document.deploy_api[each.key].json
}
