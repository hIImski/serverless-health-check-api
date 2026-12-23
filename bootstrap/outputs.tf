output "deploy_role_arns" {
  description = "Role ARN for terraform apply, by environment"
  value       = { for env, role in aws_iam_role.deploy : env => role.arn }
}

output "plan_role_arns" {
  description = "Role ARN for terraform plan, by environment"
  value       = { for env, role in aws_iam_role.plan : env => role.arn }
}

output "state_bucket" {
  description = "Name of the S3 bucket for the Terraform state"
  value       = aws_s3_bucket.tfstate.id
}
