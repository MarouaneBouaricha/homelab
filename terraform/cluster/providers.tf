// ==============================================================================
// Terraform Settings
// ==============================================================================

terraform {
  # >= 1.10 for native S3 state locking (use_lockfile), see backend.tf
  required_version = ">= 1.10"

  required_providers {
    proxmox = {
      source  = "bpg/proxmox"
      version = "0.124.0"
    }
    talos = {
      source  = "siderolabs/talos"
      version = "0.12.0"
    }
  }
}

// ==============================================================================
// Proxmox Provider
// ==============================================================================

provider "proxmox" {
  endpoint = var.proxmox_endpoint
  username = var.proxmox_username
  password = var.proxmox_password

  # Proxmox ships with a self-signed certificate by default
  insecure = true
}
