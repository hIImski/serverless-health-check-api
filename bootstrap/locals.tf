locals {
  environments = toset(["staging", "prod"])

  # Immutable subject format: owner and repository names with their IDs.
  github_subject = "repo:hIImski@154964848/serverless-health-check-api@1508678591"
}
