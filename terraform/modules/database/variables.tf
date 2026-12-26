variable "environment" {
  description = "Environment name, used as the prefix of all resource names"
  type        = string
}

variable "deletion_protection" {
  description = "Block the deletion of the table"
  type        = bool
}

variable "deploy_role_arn" {
  description = "Role that manages the KMS key and creates the table with it"
  type        = string
}

variable "plan_role_arn" {
  description = "Role that reads the KMS key settings for terraform plan"
  type        = string
}
