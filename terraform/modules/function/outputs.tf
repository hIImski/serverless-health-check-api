output "function_name" {
  description = "Name of the Lambda function"
  value       = aws_lambda_function.this.function_name
}

output "alias_name" {
  description = "Name of the alias that receives the requests"
  value       = aws_lambda_alias.live.name
}

output "alias_invoke_arn" {
  description = "ARN that API Gateway uses to call the alias"
  value       = aws_lambda_alias.live.invoke_arn
}
