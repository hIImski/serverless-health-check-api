locals {
  environments = toset(["staging", "prod"])

  # Immutable subject format: owner and repository names with their IDs.
  github_subject = "repo:hIImski@154964848/serverless-health-check-api@1508678591"
}

resource "aws_iam_openid_connect_provider" "github" {
  url            = "https://token.actions.githubusercontent.com"
  client_id_list = ["sts.amazonaws.com"]
}

# Plan roles: read-only, for pull requests and for the plan on main before an approval.

data "aws_iam_policy_document" "plan_trust" {
  statement {
    actions = ["sts:AssumeRoleWithWebIdentity"]

    principals {
      type        = "Federated"
      identifiers = [aws_iam_openid_connect_provider.github.arn]
    }

    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:aud"
      values   = ["sts.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:sub"
      values = [
        "${local.github_subject}:pull_request",
        "${local.github_subject}:ref:refs/heads/main",
      ]
    }
  }
}

resource "aws_iam_role" "plan" {
  for_each = local.environments

  name               = "${each.key}-github-plan-role"
  description        = "Terraform plan for ${each.key} from GitHub Actions"
  assume_role_policy = data.aws_iam_policy_document.plan_trust.json

  tags = {
    Environment = each.key
  }
}

data "aws_iam_policy_document" "plan_state" {
  for_each = local.environments

  statement {
    sid       = "ListStateBucket"
    actions   = ["s3:ListBucket"]
    resources = [aws_s3_bucket.tfstate.arn]
  }

  # No write access, so plans must run with -lock=false.
  statement {
    sid       = "ReadState"
    actions   = ["s3:GetObject"]
    resources = ["${aws_s3_bucket.tfstate.arn}/${each.key}/terraform.tfstate"]
  }
}

resource "aws_iam_role_policy" "plan_state" {
  for_each = local.environments

  name   = "${each.key}-terraform-state-read"
  role   = aws_iam_role.plan[each.key].id
  policy = data.aws_iam_policy_document.plan_state[each.key].json
}

# Deploy roles: only for jobs that run in the matching GitHub environment.
# The token has no branch, so each GitHub environment must allow only the main branch.

data "aws_iam_policy_document" "deploy_trust" {
  for_each = local.environments

  statement {
    actions = ["sts:AssumeRoleWithWebIdentity"]

    principals {
      type        = "Federated"
      identifiers = [aws_iam_openid_connect_provider.github.arn]
    }

    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:aud"
      values   = ["sts.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:sub"
      values   = ["${local.github_subject}:environment:${each.key}"]
    }
  }
}

resource "aws_iam_role" "deploy" {
  for_each = local.environments

  name               = "${each.key}-github-deploy-role"
  description        = "Terraform apply for ${each.key} from GitHub Actions"
  assume_role_policy = data.aws_iam_policy_document.deploy_trust[each.key].json

  tags = {
    Environment = each.key
  }
}

data "aws_iam_policy_document" "deploy_state" {
  for_each = local.environments

  statement {
    sid       = "ListStateBucket"
    actions   = ["s3:ListBucket"]
    resources = [aws_s3_bucket.tfstate.arn]
  }

  statement {
    sid       = "ReadWriteState"
    actions   = ["s3:GetObject", "s3:PutObject"]
    resources = ["${aws_s3_bucket.tfstate.arn}/${each.key}/terraform.tfstate"]
  }

  statement {
    sid       = "LockState"
    actions   = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject"]
    resources = ["${aws_s3_bucket.tfstate.arn}/${each.key}/terraform.tfstate.tflock"]
  }
}

resource "aws_iam_role_policy" "deploy_state" {
  for_each = local.environments

  name   = "${each.key}-terraform-state-write"
  role   = aws_iam_role.deploy[each.key].id
  policy = data.aws_iam_policy_document.deploy_state[each.key].json
}
