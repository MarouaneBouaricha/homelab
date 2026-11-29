# Terraform state backend

One-time bootstrap that creates the S3 bucket holding the state of
[`../cluster`](../cluster). This module keeps its own state **locally**
(`terraform.tfstate`, git-ignored): back that file up, or import the bucket
later if you lose it.

## Prerequisites

- Terraform >= 1.10 (S3 native locking)
- AWS CLI v2 with a profile allowed to manage S3

```bash
aws configure --profile homelab
export AWS_PROFILE=homelab
aws sts get-caller-identity
```

## Create the bucket

```bash
terraform init
terraform apply -var="project_name=atlas-homelab"
terraform output s3_bucket_name   # -> bucket in ../cluster/backend-config.hcl
```

## Migrating from the DynamoDB lock table

Earlier versions of this module also created a DynamoDB table for locking.
`../cluster` now uses `use_lockfile = true`, so the table is unused. The next
`terraform apply` here deletes it; remove `dynamodb_table` from
`../cluster/backend-config.hcl` first.

The bucket is named `<project_name>-tf-state-<random>`. For a bucket created
by the old module (`<project>-<environment>-tf-state-<random>`), pass the old
prefix so the name stays the same, e.g. `-var="project_name=k8s-lab-dev"`.
`prevent_destroy` stops any accidental replacement.
