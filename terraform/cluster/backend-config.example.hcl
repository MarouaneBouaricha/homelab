# Copy to backend-config.hcl (git-ignored) and fill in the bucket created by
# ../state-backend (`terraform output s3_bucket_name` there).
bucket = "atlas-homelab-tf-state-xxxxxxxx"
key    = "homelab/terraform.tfstate"
region = "us-east-1"
