output "s3_bucket_name" {
  description = "Put this in terraform/cluster/backend-config.hcl as `bucket`."
  value       = aws_s3_bucket.terraform_state.id
}

output "s3_bucket_arn" {
  description = "ARN of the state bucket."
  value       = aws_s3_bucket.terraform_state.arn
}
