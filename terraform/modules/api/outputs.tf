output "health_url" {
  description = "URL of the /health endpoint"
  value       = "${aws_api_gateway_stage.this.invoke_url}${aws_api_gateway_resource.health.path}"
}
