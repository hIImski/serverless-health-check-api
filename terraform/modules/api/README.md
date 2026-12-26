# API module

This module creates the REST API with the `/health` endpoint. API Gateway checks the API key, the request rate and the body, then calls the Lambda.

## Resources

| Resource | Name | Settings |
| --- | --- | --- |
| REST API | `<env>-health-check-api` | Regional, TLS 1.2 or later, `/health` accepts GET and POST |
| Stage | `<env>` | 5 requests per second, bursts of 10 |
| API key | `<env>-health-check-api-key` | AWS generates the value |
| Usage plan | `<env>-health-check-usage-plan` | Connects the API key to the stage |

## Inputs

| Name | Type | Description |
| --- | --- | --- |
| `environment` | `string` | Environment name, used as the prefix of all resource names |
| `function_name` | `string` | Name of the Lambda function that handles the requests |
| `function_alias` | `string` | Alias of the Lambda function that receives the requests |
| `function_invoke_arn` | `string` | ARN that API Gateway uses to call the alias |

## Outputs

| Name | Description |
| --- | --- |
| `health_url` | URL of the `/health` endpoint |
| `api_key_id` | ID of the API key, used to read its value from AWS |

## Responses from API Gateway

These requests do not reach the Lambda.

| Status | Reason |
| --- | --- |
| 400 | The body of a POST request is not a JSON object with the key `payload` |
| 401 | The API key is missing or wrong |
| 404 | The path is not `/health` |
| 405 | The method is not GET or POST |
| 429 | Too many requests |

## Limits

- Terraform stores the value of the API key in the state. Only the CI roles and the administrator can read the state.
- AWS applies the throttling limits on a best-effort basis. Some requests can go over the limit.
