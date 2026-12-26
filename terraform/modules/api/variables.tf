variable "environment" {
  description = "Environment name, used as the prefix of all resource names"
  type        = string
}

variable "function_name" {
  description = "Name of the Lambda function that handles the requests"
  type        = string
}

variable "function_alias" {
  description = "Alias of the Lambda function that receives the requests"
  type        = string
}

variable "function_invoke_arn" {
  description = "ARN that API Gateway uses to call the alias"
  type        = string
}
