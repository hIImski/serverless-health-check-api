# Function module

This module creates the health check Lambda, its log group and its IAM role. The Lambda logs each request and saves it to DynamoDB.

## Before you start

- Apply `bootstrap/`. It creates the permissions boundary for the role and the private network.
- Run `lambda/build.sh`. It collects the code and the dependencies that this module puts in the zip file.

## Resources

| Resource | Name | Settings |
| --- | --- | --- |
| Lambda function | `<env>-health-check-function` | Python 3.14, arm64, 256 MB, timeout of 10 seconds, private subnets |
| Lambda alias | `live` | Points to the newest version |
| Log group | `<env>-health-check-function` | Keeps the logs for 365 days |
| IAM role | `<env>-health-check-function-role` | Has the permissions boundary from `bootstrap/` |

## Inputs

| Name | Type | Description |
| --- | --- | --- |
| `environment` | `string` | Environment name, used as the prefix of all resource names |
| `package_dir` | `string` | Directory with the Lambda code and its dependencies |
| `permissions_boundary_arn` | `string` | Permissions boundary for the Lambda role |
| `subnet_ids` | `list(string)` | Private subnets for the Lambda |
| `security_group_id` | `string` | Security group for the Lambda |
| `table_name` | `string` | Name of the DynamoDB table that stores the requests |
| `table_arn` | `string` | ARN of the DynamoDB table that stores the requests |
| `table_key_arn` | `string` | ARN of the KMS key that encrypts the table |

## Permissions of the role

The role can do only these actions:

- Write to its own log group.
- Add items to the requests table. The role cannot read or delete items.
- Decrypt with the KMS key of the table, only through DynamoDB.
- Connect the function to the VPC. Only the Lambda service can use this permission, the boundary denies it for the code.

## Versions

Terraform publishes a new version when the code or the settings change. Callers use the `live` alias. For a rollback, revert the commit and deploy again.

## Outputs

| Name | Description |
| --- | --- |
| `function_name` | Name of the Lambda function |
| `alias_name` | Name of the alias that receives the requests |
| `alias_invoke_arn` | ARN that API Gateway uses to call the alias |
