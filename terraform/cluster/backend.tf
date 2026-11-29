# ============================================================================
# Remote state: S3 bucket created by ../state-backend
# ============================================================================
# Values (bucket, key, region) live in backend-config.hcl (git-ignored):
#   cp backend-config.example.hcl backend-config.hcl
#   terraform init -backend-config=backend-config.hcl
#
# Locking uses S3 native lock files (Terraform >= 1.10), no DynamoDB needed.
# ============================================================================

terraform {
  backend "s3" {
    encrypt      = true
    use_lockfile = true
  }
}
