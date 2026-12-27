# private network for the lambda, no internet gateway and no nat
# It is here and not in terraform/, so the pipeline cannot open it.

resource "aws_vpc" "this" {
  # checkov:skip=CKV2_AWS_11:only the lambda uses this network and it can reach only dynamodb, flow logs not worth the cost

  for_each = local.environments

  cidr_block           = local.vpc_cidrs[each.key]
  enable_dns_hostnames = true

  tags = {
    Name        = "${each.key}-health-check"
    Environment = each.key
  }
}

# every vpc gets a default group with open rules and it can't be deleted
# no rules are listed here, so terraform removes all default rules
resource "aws_default_security_group" "this" {
  for_each = local.environments

  vpc_id = aws_vpc.this[each.key].id

  tags = {
    Name        = "${each.key}-default-unused"
    Environment = each.key
  }
}

resource "aws_subnet" "private" {
  for_each = local.private_subnets

  vpc_id            = aws_vpc.this[each.value.environment].id
  availability_zone = "${var.region}${each.value.zone}"
  cidr_block        = cidrsubnet(local.vpc_cidrs[each.value.environment], 2, each.value.index)

  tags = {
    Name        = "${each.value.environment}-health-check-private-${each.value.zone}"
    Environment = each.value.environment
  }
}

resource "aws_route_table" "private" {
  for_each = local.environments

  vpc_id = aws_vpc.this[each.key].id

  tags = {
    Name        = "${each.key}-health-check-private"
    Environment = each.key
  }
}

resource "aws_route_table_association" "private" {
  for_each = local.private_subnets

  subnet_id      = aws_subnet.private[each.key].id
  route_table_id = aws_route_table.private[each.value.environment].id
}

# only lambda can use this endpoint, and only to add items to its own table
data "aws_iam_policy_document" "dynamodb_endpoint" {
  for_each = local.environments

  statement {
    sid       = "SaveRequests"
    actions   = ["dynamodb:PutItem"]
    resources = ["arn:aws:dynamodb:${var.region}:${data.aws_caller_identity.current.account_id}:table/${each.key}-requests-db"]

    # gateway endpoints need "*" here, the condition allows only the lambda role
    principals {
      type        = "AWS"
      identifiers = ["*"]
    }

    condition {
      test     = "ArnEquals"
      variable = "aws:PrincipalArn"
      values   = [local.function_role_arns[each.key]]
    }
  }
}

resource "aws_vpc_endpoint" "dynamodb" {
  for_each = local.environments

  vpc_id          = aws_vpc.this[each.key].id
  service_name    = "com.amazonaws.${var.region}.dynamodb"
  route_table_ids = [aws_route_table.private[each.key].id]
  policy          = data.aws_iam_policy_document.dynamodb_endpoint[each.key].json

  tags = {
    Name        = "${each.key}-health-check-dynamodb"
    Environment = each.key
  }
}

resource "aws_security_group" "function" {
  # checkov:skip=CKV2_AWS_5:the lambda in terraform/ uses it
  for_each = local.environments

  name        = "${each.key}-health-check-function"
  description = "Health check Lambda: only HTTPS to DynamoDB"
  vpc_id      = aws_vpc.this[each.key].id

  tags = {
    Name        = "${each.key}-health-check-function"
    Environment = each.key
  }
}

resource "aws_vpc_security_group_egress_rule" "dynamodb" {
  for_each = local.environments

  security_group_id = aws_security_group.function[each.key].id
  description       = "HTTPS to DynamoDB"
  prefix_list_id    = aws_vpc_endpoint.dynamodb[each.key].prefix_list_id
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443

  tags = {
    Environment = each.key
  }
}
