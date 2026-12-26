output "health_url" {
  description = "URL of the /health endpoint"
  value       = "${aws_api_gateway_stage.this.invoke_url}${aws_api_gateway_resource.health.path}"
}

output "api_key_id" {
  description = "ID of the API key, used to read its value from AWS"
  value       = aws_api_gateway_api_key.this.id
}
