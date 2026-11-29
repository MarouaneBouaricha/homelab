variable "region" {
  description = "AWS region of the state bucket."
  type        = string
  default     = "us-east-1"
}

variable "project_name" {
  description = "Prefix for the bucket name (lowercase letters, digits, hyphens)."
  type        = string
  default     = "atlas-homelab"

  validation {
    condition     = can(regex("^[a-z0-9-]+$", var.project_name))
    error_message = "Project name must contain only lowercase letters, numbers, and hyphens."
  }
}
