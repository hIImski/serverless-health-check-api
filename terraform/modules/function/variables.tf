variable "environment" {
  description = "Environment name, used as the prefix of all resource names"
  type        = string
}

variable "package_dir" {
  description = "Directory with the Lambda code and its dependencies"
  type        = string
}

variable "permissions_boundary_arn" {
  description = "Permissions boundary for the Lambda role"
  type        = string
}

variable "subnet_ids" {
  description = "Private subnets for the Lambda"
  type        = list(string)
}

variable "security_group_id" {
  description = "Security group for the Lambda"
  type        = string
}

variable "table_name" {
  description = "Name of the DynamoDB table that stores the requests"
  type        = string
}

variable "table_arn" {
  description = "ARN of the DynamoDB table that stores the requests"
  type        = string
}

variable "table_key_arn" {
  description = "ARN of the KMS key that encrypts the table"
  type        = string
}
