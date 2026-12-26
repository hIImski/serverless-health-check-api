variable "environment" {
  description = "Environment name, used as the prefix of all resource names"
  type        = string

  validation {
    condition     = contains(["staging", "prod"], var.environment)
    error_message = "The environment must be staging or prod."
  }
}

variable "deletion_protection" {
  description = "Block the deletion of the requests table"
  type        = bool
}

variable "region" {
  description = "AWS region for all resources"
  type        = string
  default     = "eu-north-1"
}

variable "allowed_account_ids" {
  description = "AWS account IDs that Terraform can use. Protects against a wrong AWS profile"
  type        = list(string)

  validation {
    condition = (
      length(var.allowed_account_ids) > 0 &&
      alltrue([for id in var.allowed_account_ids : can(regex("^[0-9]{12}$", id))])
    )
    error_message = "Set at least one 12-digit account ID. An empty value turns the protection off."
  }
}
