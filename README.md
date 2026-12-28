# Serverless health check API

This project runs a `/health` endpoint on AWS. The endpoint logs each request to CloudWatch and saves it to DynamoDB. Terraform creates the infrastructure, and GitHub Actions deploys it to `staging` and `prod`.

## Contents

- [Repository](#repository)
- [CI/CD pipeline](#cicd-pipeline)
- [Prerequisites](#prerequisites)
  - [Local shell](#local-shell)
- [First setup](#first-setup)
- [Deploy staging](#deploy-staging)
  - [Deploy from your computer](#deploy-from-your-computer)
- [Test the endpoint](#test-the-endpoint)
- [Design choices](#design-choices)
- [Security](#security)
  - [IAM wildcards](#iam-wildcards)
- [Known limits](#known-limits)
- [Teardown](#teardown)

## Repository

| Path | Contents |
| --- | --- |
| `bootstrap/` | State bucket, GitHub login to AWS, CI roles and private networks. An administrator applies it by hand. |
| `terraform/` | The application. The pipeline applies it once for each environment. |
| `terraform/modules/` | Modules for the [database](terraform/modules/database/README.md), the [function](terraform/modules/function/README.md) and the [API](terraform/modules/api/README.md) |
| `lambda/` | Python code, tests, locked dependencies and the build script |
| `.github/workflows/` | CI/CD pipeline |

All resource names start with the environment, for example `staging-requests-db`. Resources that both environments use start with `shared`.

## CI/CD pipeline

```mermaid
flowchart LR
    pr[Pull request] --> prchecks[Checks] & plans["Plan staging<br/>Plan prod"]
    merge[Merge to main] --> checks[Checks] --> staging["Deploy staging<br/>+ smoke test"] --> approval{{Manual approval}} --> prod["Deploy prod<br/>+ smoke test"]
```

| Workflow | Runs on | Steps |
| --- | --- | --- |
| `checks.yml` | Pull request, and before each deployment | Terraform format and validation, Checkov security scan, Lambda unit tests, dependency scan with `uv audit` |
| `plan.yml` | Pull request | `terraform plan` for both environments with a read-only role |
| `deploy.yml` | Merge to `main` | Checks, then `staging`, then `prod` after an approval |
| `deploy-environment.yml` | Called by `deploy.yml` | Lambda package, plan, apply and smoke test for one environment |

- A failed check stops the deployment before Terraform connects to AWS.
- The smoke test sends a GET and a POST request with the API key and expects 200. It expects 401 without the key, and 400 for a POST request without `payload`.
- The pipeline builds the Lambda package from locked dependencies. Terraform publishes a new Lambda version only when the package or the settings change. The `live` alias points to the newest version.
- To roll back, revert the commit and merge.
- Dependabot looks for new versions of `boto3` and the GitHub Actions each week, and opens a pull request when it finds one.

GitHub Actions gets short-lived AWS credentials through OpenID Connect (OIDC). The repository has no AWS access keys.

## Prerequisites

**Tools:**

| Tool | Version | Used for |
| --- | --- | --- |
| Terraform | 1.17.3 | All Terraform commands. Other 1.17 versions work too. |
| AWS CLI | 2.44.6 | Account ID, API key, logs and table. `aws login` needs 2.32 or later. |
| uv | 0.12.10 | Lambda package and dependency scan |
| Python | 3.14.11 | Lambda unit tests |
| Checkov | 3.4.15 | Security scan |
| GitHub CLI | 2.108.0 | Optional. You can do the same steps on the GitHub website. |

You need only Terraform, AWS CLI and uv to deploy from your computer.

[mise](https://mise.jdx.dev) can install the tools for you. The versions are in `mise.toml`, and the pipeline uses the same file. [Activate mise in your shell](https://mise.jdx.dev/getting-started.html#activate-mise), then run this in the root of the repository:

```bash
mise trust && mise install
```

**AWS:** you need one account and a local AWS CLI profile with administrator access. Use this profile for `bootstrap/`, for local commands and for the teardown.

> [!NOTE]
> An AWS account can have only one OIDC provider for GitHub. If your account has one, import it after `terraform init` in [First setup](#first-setup):
>
> `terraform import aws_iam_openid_connect_provider.github "arn:aws:iam::${ACCOUNT_ID}:oidc-provider/token.actions.githubusercontent.com"`
>
> The teardown then also deletes it. Before you destroy `bootstrap/`, run `terraform state rm aws_iam_openid_connect_provider.github` to keep it for your other repositories.

**GitHub:**

| Type | Name | Value |
| --- | --- | --- |
| Repository secret | `AWS_ACCOUNT_ID` | The 12-digit AWS account ID |
| Environment | `staging` | Deployment branches: only `main` |
| Environment | `prod` | Deployment branches: only `main`. Add a required reviewer for the approval. |

> [!IMPORTANT]
> Limit both environments to `main`. AWS checks the repository and the environment of a deployment job, but not the branch.

You can create them on the GitHub website or with the GitHub CLI. For the CLI, set up the [local shell](#local-shell) first.

```bash
OWNER="<owner>"
REPO="<repo>"

gh secret set AWS_ACCOUNT_ID --repo "$OWNER/$REPO" --body "$ACCOUNT_ID"

# staging: only main can deploy
gh api -X PUT "repos/$OWNER/$REPO/environments/staging" \
  -F "deployment_branch_policy[protected_branches]=false" \
  -F "deployment_branch_policy[custom_branch_policies]=true"
gh api "repos/$OWNER/$REPO/environments/staging/deployment-branch-policies" -f name=main

# prod: only main can deploy, and you approve each deployment
gh api -X PUT "repos/$OWNER/$REPO/environments/prod" \
  -F "deployment_branch_policy[protected_branches]=false" \
  -F "deployment_branch_policy[custom_branch_policies]=true" \
  -f "reviewers[][type]=User" \
  -F "reviewers[][id]=$(gh api user --jq .id)"
gh api "repos/$OWNER/$REPO/environments/prod/deployment-branch-policies" -f name=main
```

**Terraform variables:**

| Name | Set in | Description |
| --- | --- | --- |
| `environment` | `<env>.tfvars` | `staging` or `prod` |
| `deletion_protection` | `<env>.tfvars` | Blocks the deletion of the requests table. It is on in `prod`. |
| `allowed_account_ids` | Environment variable `TF_VAR_allowed_account_ids`. [Local shell](#local-shell) and the workflows set it. | Accounts that Terraform can use. This list protects against a wrong AWS profile. |
| `region` | Default | `eu-north-1` |

### Local shell

Run this in the root of the repository before you use the commands in this README:

```bash
export AWS_PROFILE="<your profile>"
export AWS_REGION=eu-north-1
export ACCOUNT_ID=$(aws sts get-caller-identity --query Account --output text)
export BUCKET="shared-health-check-tfstate-${ACCOUNT_ID}-eu-north-1-an"
export TF_VAR_allowed_account_ids="[\"${ACCOUNT_ID}\"]"
```

## First setup

Do this once for each AWS account.

1. In a fork or a copy, set `github_subject` in `bootstrap/locals.tf` to your repository. In a fork, also enable the workflows in the **Actions** tab. This command prints the value for `github_subject`:

   ```bash
   gh api repos/$OWNER/$REPO --jq '"repo:\(.owner.login)@\(.owner.id)/\(.name)@\(.id)"'
   ```

2. Create the resources of `bootstrap/` with a local state. The state bucket does not exist yet, so move the backend file away first:

   ```bash
   cd bootstrap
   mv backend.tf backend.tf.off
   terraform init
   terraform apply
   ```

3. Move the state to the new bucket:

   ```bash
   mv backend.tf.off backend.tf
   terraform init -migrate-state -backend-config="bucket=$BUCKET"
   terraform state list
   ```

4. Make sure that the last command lists the resources from the new bucket. Only then delete the local state:

   ```bash
   rm terraform.tfstate*
   cd ..
   ```

5. Create the GitHub secret and the environments from [Prerequisites](#prerequisites).

Apply `bootstrap/` again when it changes. Do it before you open a pull request that needs the change, because the plan of the pull request uses it too. The pipeline does not apply it, so the pipeline cannot give itself more permissions.

## Deploy staging

1. Create a branch, push your change and open a pull request to `main`.
2. Read the `Plan staging` and `Plan prod` logs. They show what the merge changes.
3. Merge the pull request when the checks pass. The **Deploy** workflow starts.
4. Open the run in the **Actions** tab. `Staging / Deploy` deploys the change and runs the smoke test.
5. The run then waits for the approval of `prod`. To release, select **Review deployments**, then `prod`, then **Approve and deploy**. To deploy only `staging`, select **Reject**.

If more than one run waits for approval, approve only the newest. An older run deploys older code.

To deploy without a change, open the last **Deploy** run and select **Re-run all jobs**.

### Deploy from your computer

Use this only when the pipeline is not available. Start from the root of the repository:

```bash
lambda/build.sh
cd terraform
terraform init -reconfigure -backend-config=staging.s3.tfbackend -backend-config="bucket=$BUCKET" &&
  terraform apply -var-file="staging.tfvars"
```

> [!WARNING]
> Terraform does not compare the state with the `.tfvars` file. Use the same environment name in both commands. If `init` fails, the folder still uses the state of the last environment.

## Test the endpoint

Get the URL and the API key. Start from the root of the repository:

```bash
cd terraform
terraform init -reconfigure -backend-config=staging.s3.tfbackend -backend-config="bucket=$BUCKET" &&
  URL=$(terraform output -raw health_url) &&
  API_KEY=$(aws apigateway get-api-key --api-key "$(terraform output -raw api_key_id)" \
    --include-value --query value --output text)
```

Send a GET and a POST request:

```bash
curl -i "$URL" -H "x-api-key: $API_KEY"

curl -i "$URL" -H "x-api-key: $API_KEY" -H "Content-Type: application/json" -d '{"payload": "test"}'
```

Both return 200:

```json
{"status": "healthy", "message": "Request processed and saved."}
```

API Gateway rejects these requests, and they do not reach the Lambda:

| Request | Status |
| --- | --- |
| POST without a `payload` field in the JSON body | 400 |
| No API key, or a wrong one | 401 |
| Unknown path | 404 |
| Method other than GET or POST | 405 |
| More than 5 requests per second, with bursts of 10 | 429 |

Try the rejected requests:

```bash
# 400: no payload field
curl -i "$URL" -H "x-api-key: $API_KEY" -H "Content-Type: application/json" -d '{"name": "test"}'

# 400: the body is not JSON
curl -i "$URL" -H "x-api-key: $API_KEY" -H "Content-Type: application/json" -d 'test'

# 401: no API key
curl -i "$URL"

# 401: wrong API key
curl -i "$URL" -H "x-api-key: wrong"

# 404: unknown path
curl -i "$URL/unknown" -H "x-api-key: $API_KEY"

# 405: wrong method
curl -i -X DELETE "$URL" -H "x-api-key: $API_KEY"
```

Read the logs and the saved requests:

```bash
aws logs tail staging-health-check-function --since 10m
aws dynamodb scan --table-name staging-requests-db --max-items 5
```

## Design choices

| Choice | Reason |
| --- | --- |
| REST API, not HTTP API | Only the REST API has API keys, usage plans and request validation. |
| One Terraform root with a `.tfvars` file for each environment | Both environments run the same code. Each one has its own state file. |
| `.s3.tfbackend` files | A Terraform backend block cannot use variables, so `init` gets the path of the state from a file. |
| Separate `bootstrap/` | The CI roles must exist before the first deployment, and the pipeline must not change its own permissions. |
| Networks in `bootstrap/` | The pipeline can connect the Lambda to its network, but it cannot change the network or open it to the internet. |
| Gateway endpoint for DynamoDB | It is free. A NAT gateway costs money each hour and opens a way to the internet. |
| Payload check in API Gateway and in the Lambda | API Gateway blocks invalid requests early. The Lambda check covers calls that do not come through the API. |
| Plan and apply in one job, after the approval | The approver reads the `prod` plan of the pull request. The deploy job then makes a new plan, which can differ if `prod` changed in the meantime. To apply the approved plan itself, the pipeline must pass the plan file and the Lambda package between jobs. The plan file contains the API key, and artifacts of a public repository are public, so it also needs encryption. One person deploys this project, so the risk is low. A team needs the saved plan. |
| Standard HTTP status codes | API Gateway returns 403 for a wrong key, path and method by default. The API returns 401, 404 and 405. |
| Pinned tools, providers, actions and Python packages | Local and CI runs use the same versions. |

**Assumptions:**

- A GET request has no body, so only POST requests need `payload`.
- Both environments share one AWS account to keep the task small. A company uses a separate account for each environment.

## Security

- **Encryption.** Each table has its own customer managed KMS key with yearly rotation. The key policy names the CI roles of its environment.
- **Lambda role.** It can write to its own log group, add items to its own table and use the table key through DynamoDB. It cannot read or delete items.
- **Private network.** The Lambda runs in its own VPC in each environment. The VPC has no route to the internet. DynamoDB is the only service that the Lambda can connect to, and the endpoint accepts only its role and its table. DNS lookups still work.
- **CI roles.** Each environment has a read-only plan role and a deploy role. The deploy role can change only the resources of its environment. It can also read APIs that have no `Environment` tag.
- **Permissions boundary.** The pipeline can create the Lambda role only with a boundary. The role cannot get more permissions than the boundary allows.
- **API key.** AWS generates the value. The Lambda removes the key from the event before it logs or saves the request.
- **Security scan.** Checkov must pass before each deployment. Each skipped check has a reason in the code.

### IAM wildcards

These permissions use a wildcard because AWS does not support a narrower resource, or because AWS generates the ID:

| Permission | Reason | Limit |
| --- | --- | --- |
| `kms:ListAliases`, `logs:DescribeLogGroups` | AWS supports only `*` | Read-only |
| `kms:CreateKey`, `kms:TagResource` | A new key has no ARN yet | `Environment` tag. A key without this tag is protected only by its key policy. |
| `apigateway` actions on APIs, API keys and usage plans | AWS generates the IDs | `Environment` tag. After a delete, Terraform reads the API without a tag, so the role can read APIs that have no tag. |
| `logs:CreateLogStream`, `logs:PutLogEvents` | The Lambda service generates the stream names | One log group |
| `ec2:Describe*` actions of the CI roles | AWS supports only `*` | Read-only |
| `ec2` actions on network interfaces in the Lambda role | The Lambda service needs `*` to connect the function to the VPC | The permissions boundary denies these actions for the code of the function. |
| `kms:Decrypt` in the permissions boundary | AWS generates the key ID | Only through DynamoDB. The policy of the role names the exact key. |

In a key policy, the resource `*` means only the key that has the policy.

The key policy also allows `kms:*` to the AWS account. This is the AWS default. It lets IAM policies give access to the key, and the Lambda role gets `kms:Decrypt` this way. Without it, nobody can manage the key after the CI roles are deleted.

## Known limits

- **Shared account.** IAM checks the resource in the URL of an API Gateway request, but not an ID inside the request. Tests on AWS showed that the `staging` deploy role can read the `prod` API key this way. It can also make its own API key work on the `prod` URL. The role cannot change the `prod` API. Separate accounts remove this risk.
- **VPC connection.** The pipeline manages the settings of the Lambda, so a merged change can remove the Lambda from the VPC. An IAM condition can require the VPC, but it can also block updates that do not send the VPC settings.
- **API key in the state.** Terraform stores the value of the API key in the state, and the plan roles can read it. A person who can push a branch to this repository can get the key. Forks do not get AWS access.
- **Authentication.** AWS does not recommend API keys as the only authentication. For real users, add IAM, Cognito or a Lambda authorizer.
- **Throttling.** AWS applies the limits on a best-effort basis. AWS WAF gives stronger protection, for an additional monthly cost.
- **Logs.** The Lambda logs only the requests that reach it. API Gateway access logs need a role for the whole account, so they are off.
- **Large requests.** A DynamoDB item can have at most 400 KB. The Lambda logs a larger request but cannot save it, and the client gets a server error.
- **Personal data.** The logs and the table contain the IP address of the client. CloudWatch deletes the logs after 365 days. The table keeps its items.
- **Tags.** The pipeline cannot change the tags of an existing API, API key or usage plan. An administrator must apply such a change.

## Teardown

> [!CAUTION]
> These steps delete all data. You cannot undo them.

Set up the [local shell](#local-shell) first. Start each step from the root of the repository.

1. Stop the pipeline, so that a merge does not create the resources again:

   ```bash
   gh workflow disable deploy.yml
   ```

2. Build the Lambda package. Terraform needs it for the destroy too:

   ```bash
   lambda/build.sh
   ```

3. Destroy `prod`. The first `apply` turns off the deletion protection of the table:

   ```bash
   cd terraform
   terraform init -reconfigure -backend-config=prod.s3.tfbackend -backend-config="bucket=$BUCKET" &&
     terraform apply -var-file="prod.tfvars" -var="deletion_protection=false" &&
     terraform destroy -var-file="prod.tfvars" -var="deletion_protection=false"
   ```

4. Destroy `staging`:

   ```bash
   cd terraform
   terraform init -reconfigure -backend-config=staging.s3.tfbackend -backend-config="bucket=$BUCKET" &&
     terraform destroy -var-file="staging.tfvars"
   ```

5. Destroy `bootstrap/`. Do this last, because its bucket contains the state of both environments. AWS needs up to 45 minutes to release the network interfaces of the Lambda, so the subnets and security groups can take that long.

   The `perl` command replaces the `lifecycle` block of the bucket with `force_destroy = true`, so that Terraform can delete it. You can also edit the block by hand. The next commands apply this change, move the state to your computer and destroy the resources:

   ```bash
   cd bootstrap
   perl -0pi -e 's/lifecycle \{\s*prevent_destroy = true\s*\}/force_destroy = true/' s3-state.tf
   terraform init -reconfigure -backend-config="bucket=$BUCKET" &&
     terraform apply &&
     mv backend.tf backend.tf.off &&
     terraform init -migrate-state &&
     terraform destroy
   ```

6. Delete the GitHub secret and the environments:

   ```bash
   OWNER="<owner>"
   REPO="<repo>"

   gh secret delete AWS_ACCOUNT_ID --repo "$OWNER/$REPO"
   gh api -X DELETE "repos/$OWNER/$REPO/environments/staging"
   gh api -X DELETE "repos/$OWNER/$REPO/environments/prod"
   ```

AWS deletes the two KMS keys after a waiting period of 30 days. Keys in the waiting period cost nothing.

AWS also keeps a backup of each deleted table for 35 days, at no cost. It then deletes the backup.
