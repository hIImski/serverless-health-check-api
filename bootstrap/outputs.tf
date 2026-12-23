output "state_bucket" {
  description = "Name of the S3 bucket for the Terraform state"
  value       = aws_s3_bucket.tfstate.id
}
