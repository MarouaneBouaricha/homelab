// ==============================================================================
// Proxmox Credentials
// ==============================================================================

variable "proxmox_endpoint" {
  description = "Proxmox API endpoint URL, e.g. https://192.168.1.10:8006/api2/json."
  type        = string
}

variable "proxmox_username" {
  description = "Proxmox API username, e.g. terraform@pve."
  type        = string
}

variable "proxmox_password" {
  description = "Proxmox API password."
  type        = string
  sensitive   = true
}

// ==============================================================================
// Global Cluster Settings
// ==============================================================================

variable "cluster_name" {
  description = "Name of the Kubernetes cluster."
  type        = string
  default     = "atlas-homelab"
}

variable "prefix" {
  description = "Prefix used for virtual machine names."
  type        = string
  default     = "talos"
}

// ==============================================================================
// Proxmox Node Settings
// ==============================================================================

variable "proxmox_node_name" {
  description = "Proxmox node where the virtual machines are created."
  type        = string
  default     = "server1"
}

variable "proxmox_network_bridge" {
  description = "Proxmox bridge the virtual machines are attached to."
  type        = string
  default     = "vmbr0"
}

// ==============================================================================
// Talos / Kubernetes Versions
// ==============================================================================

variable "talos_version" {
  description = "Talos Linux version used for the boot image and the machine config contract."
  type        = string
  default     = "v1.11.3"
}

variable "talos_schematic_id" {
  description = <<-EOT
    Optional Talos Image Factory schematic ID. Leave null to build one from
    ../../talos/schematic.yaml. Set it to pin an existing image: changing the
    image of running VMs forces Terraform to recreate them.
  EOT
  type        = string
  default     = null
}

variable "kubernetes_version" {
  description = "Kubernetes version deployed by Talos."
  type        = string
  default     = "1.34.13"
}

variable "cilium_version" {
  description = "Cilium chart version installed at bootstrap. Keep in sync with kubernetes/infrastructure/controllers/cilium/release.yaml."
  type        = string
  # renovate: datasource=helm depName=cilium registryUrl=https://helm.cilium.io
  default = "1.20.5"
}

variable "gateway_api_version" {
  description = "Gateway API CRD release installed at bootstrap (before Cilium). Keep in sync with clusters/atlas/gateway-api.yaml."
  type        = string
  # renovate: datasource=github-releases depName=kubernetes-sigs/gateway-api
  default = "v1.7.0"
}

// ==============================================================================
// Cluster Network Settings
// ==============================================================================

variable "cluster_node_network" {
  description = "CIDR of the LAN the nodes live on."
  type        = string
  default     = "192.168.1.0/24"
}

variable "cluster_node_network_gateway" {
  description = "Default gateway of the node network."
  type        = string
  default     = "192.168.1.1"
}

variable "cluster_vip" {
  description = "Shared virtual IP for the Kubernetes API, held by the control plane nodes (same subnet as the nodes)."
  type        = string
  default     = "192.168.1.50"
}

variable "cluster_node_network_first_controller_hostnum" {
  description = "Host number of the first control plane node (60 -> 192.168.1.60)."
  type        = number
  default     = 60
}

variable "cluster_node_network_first_worker_hostnum" {
  description = "Host number of the first worker node (70 -> 192.168.1.70)."
  type        = number
  default     = 70
}

// ==============================================================================
// Tailscale (Talos system extension, node-level access)
// ==============================================================================

variable "tailscale_authkey" {
  description = "Tailscale auth key for the Talos tailscale extension. Empty disables the extension config."
  type        = string
  default     = ""
  sensitive   = true
}

variable "tailscale_routes" {
  description = <<-EOT
    Subnets the nodes advertise to the tailnet. Leave empty when the in-cluster
    Tailscale operator Connector (kubernetes/infrastructure/configs/tailscale)
    is the subnet router.
  EOT
  type        = list(string)
  default     = []
}

// ==============================================================================
// Node Resource Configuration
// ==============================================================================

variable "controller_config" {
  description = "Resources for control plane nodes."
  type = object({
    count  = number
    cpu    = number
    memory = number
    os_disk = object({
      size      = number
      datastore = string
    })
  })
  default = {
    count  = 1
    cpu    = 2
    memory = 1024 * 6

    os_disk = {
      size      = 20
      datastore = "local-lvm"
    }
  }

  validation {
    condition     = var.controller_config.count % 2 == 1
    error_message = "Use an odd number of control plane nodes (etcd quorum)."
  }
}

variable "worker_config" {
  description = "Resources for worker nodes. Each worker gets a second disk for Longhorn."
  type = object({
    count  = number
    cpu    = number
    memory = number
    os_disk = object({
      size      = number
      datastore = string
    })
    longhorn_disk = object({
      size      = number
      datastore = string
    })
  })
  default = {
    count  = 2
    cpu    = 2
    memory = 1024 * 4

    os_disk = {
      size      = 20
      datastore = "local-lvm"
    }

    longhorn_disk = {
      size      = 40
      datastore = "local-lvm"
    }
  }
}
