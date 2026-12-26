# Database module

This module creates a DynamoDB table for the health check requests. It also creates the KMS key that encrypts the table.

## Resources

| Resource | Name | Settings |
| --- | --- | --- |
| DynamoDB table | `<env>-requests-db` | Partition key `id` (string), on-demand billing, point-in-time recovery |
| KMS key | AWS generates the ID | Customer managed, yearly rotation |
| KMS alias | `alias/<env>-requests-db` | Points to the KMS key |

## Inputs

| Name | Type | Description |
| --- | --- | --- |
| `environment` | `string` | Environment name, used as the prefix of all resource names |
| `deletion_protection` | `bool` | Block the deletion of the table |
| `deploy_role_arn` | `string` | Role that manages the KMS key and creates the table with it |
| `plan_role_arn` | `string` | Role that reads the KMS key settings for `terraform plan` |

## Key access

Apply `bootstrap/` before you use this module. It creates the two CI roles that the key policy names.

- The deploy role manages the key. It can encrypt and decrypt only through DynamoDB.
- The plan role can read the key settings.
- The AWS account has full access to the key. An administrator can give access to other roles with IAM policies.

## Outputs

| Name | Description |
| --- | --- |
| `table_name` | Name of the requests table |
| `table_arn` | ARN of the requests table |
| `key_arn` | ARN of the KMS key that encrypts the table |
