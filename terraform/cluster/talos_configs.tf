// ==============================================================================
// Talos secrets and client configuration
// ==============================================================================

# Cluster CA and secrets. Never let this resource be replaced on a running
# cluster: it would invalidate every certificate.
resource "talos_machine_secrets" "machine_secrets" {
  lifecycle {
    prevent_destroy = true
  }
}

data "talos_client_configuration" "talosconfig" {
  cluster_name         = var.cluster_name
  client_configuration = talos_machine_secrets.machine_secrets.client_configuration
  endpoints            = [for node in local.controller_nodes : node.address]
  nodes                = concat([for n in local.controller_nodes : n.address], [for n in local.worker_nodes : n.address])
}

// ==============================================================================
// Machine configurations
// ==============================================================================

data "talos_machine_configuration" "controller" {
  cluster_name       = var.cluster_name
  cluster_endpoint   = local.cluster_endpoint
  talos_version      = var.talos_version
  kubernetes_version = var.kubernetes_version
  machine_type       = "controlplane"
  machine_secrets    = talos_machine_secrets.machine_secrets.machine_secrets
  config_patches     = local.config_patches_controller
}

data "talos_machine_configuration" "worker" {
  cluster_name       = var.cluster_name
  cluster_endpoint   = local.cluster_endpoint
  talos_version      = var.talos_version
  kubernetes_version = var.kubernetes_version
  machine_type       = "worker"
  machine_secrets    = talos_machine_secrets.machine_secrets.machine_secrets
  config_patches     = local.config_patches_worker
}

resource "talos_machine_configuration_apply" "controller" {
  count                       = var.controller_config.count
  depends_on                  = [proxmox_virtual_environment_vm.control_plane]
  client_configuration        = talos_machine_secrets.machine_secrets.client_configuration
  machine_configuration_input = data.talos_machine_configuration.controller.machine_configuration
  endpoint                    = local.controller_nodes[count.index].address
  node                        = local.controller_nodes[count.index].address
}

resource "talos_machine_configuration_apply" "worker" {
  count                       = var.worker_config.count
  depends_on                  = [proxmox_virtual_environment_vm.worker]
  client_configuration        = talos_machine_secrets.machine_secrets.client_configuration
  machine_configuration_input = data.talos_machine_configuration.worker.machine_configuration
  endpoint                    = local.worker_nodes[count.index].address
  node                        = local.worker_nodes[count.index].address
}

// ==============================================================================
// Bootstrap, health and kubeconfig
// ==============================================================================

resource "talos_machine_bootstrap" "bootstrap" {
  depends_on           = [talos_machine_configuration_apply.controller]
  endpoint             = local.controller_nodes[0].address
  node                 = local.controller_nodes[0].address
  client_configuration = talos_machine_secrets.machine_secrets.client_configuration
}

# Waits until etcd, the control plane and every node (CNI included) are healthy,
# so the kubeconfig is only handed out for a working cluster.
data "talos_cluster_health" "health" {
  depends_on = [
    talos_machine_bootstrap.bootstrap,
    talos_machine_configuration_apply.worker,
  ]
  client_configuration = talos_machine_secrets.machine_secrets.client_configuration
  endpoints            = [for n in local.controller_nodes : n.address]
  control_plane_nodes  = [for n in local.controller_nodes : n.address]
  worker_nodes         = [for n in local.worker_nodes : n.address]

  timeouts = {
    read = "15m"
  }
}

resource "talos_cluster_kubeconfig" "kubeconfig" {
  depends_on           = [talos_machine_bootstrap.bootstrap]
  client_configuration = talos_machine_secrets.machine_secrets.client_configuration
  node                 = local.controller_nodes[0].address
}
