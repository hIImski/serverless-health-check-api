output "table_name" {
  description = "Name of the requests table"
  value       = aws_dynamodb_table.this.name
}

output "table_arn" {
  description = "ARN of the requests table"
  value       = aws_dynamodb_table.this.arn
}

output "key_arn" {
  description = "ARN of the KMS key that encrypts the table"
  value       = aws_kms_key.this.arn
}
