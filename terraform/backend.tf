# The key comes from <env>.s3.tfbackend. The bucket name contains the account ID,
# so pass it at init: -backend-config="bucket=<name>"
terraform {
  backend "s3" {
    region       = "eu-north-1"
    use_lockfile = true
  }
}
