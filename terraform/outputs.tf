output "health_url" {
  description = "URL of the /health endpoint"
  value       = module.api.health_url
}

output "api_key_id" {
  description = "ID of the API key, used to read its value from AWS"
  value       = module.api.api_key_id
}
