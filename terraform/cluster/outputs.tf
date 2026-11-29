output "talosconfig" {
  description = "talosctl client configuration."
  value       = data.talos_client_configuration.talosconfig.talos_config
  sensitive   = true
}

output "kubeconfig" {
  description = "Admin kubeconfig (available once the cluster reports healthy)."
  value       = talos_cluster_kubeconfig.kubeconfig.kubeconfig_raw
  sensitive   = true
  depends_on  = [data.talos_cluster_health.health]
}

output "talos_schematic_id" {
  description = "Image Factory schematic used for the node image."
  value       = local.talos_schematic_id
}

output "nodes" {
  description = "Node names and addresses."
  value = {
    controlplane = local.controller_nodes
    workers      = local.worker_nodes
  }
}
