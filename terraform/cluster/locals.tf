// ==============================================================================
// Nodes
// ==============================================================================

locals {
  cluster_endpoint = "https://${var.cluster_vip}:6443"

  controller_nodes = [
    for i in range(var.controller_config.count) : {
      name    = format("controlplane-%02d", i + 1)
      address = cidrhost(var.cluster_node_network, var.cluster_node_network_first_controller_hostnum + i)
    }
  ]

  worker_nodes = [
    for i in range(var.worker_config.count) : {
      name    = format("worker-%02d", i + 1)
      address = cidrhost(var.cluster_node_network, var.cluster_node_network_first_worker_hostnum + i)
    }
  ]

  node_prefix_length = split("/", var.cluster_node_network)[1]
}

// ==============================================================================
// Talos image
// ==============================================================================

locals {
  talos_schematic_id = coalesce(var.talos_schematic_id, try(talos_image_factory_schematic.this[0].id, null))
  talos_image_url    = "https://factory.talos.dev/image/${local.talos_schematic_id}/${var.talos_version}/nocloud-amd64.raw.gz"
  # Used by `talosctl upgrade`: must carry the same schematic, or the
  # extensions (tailscale, iscsi-tools...) disappear on the next upgrade.
  talos_installer_image = "factory.talos.dev/nocloud-installer/${local.talos_schematic_id}:${var.talos_version}"
}

// ==============================================================================
// Talos machine config patches
// ==============================================================================
// Every *.yaml under ../../talos/patches/<role>/ is picked up automatically and
// rendered with templatefile(), so patches can use the variables below.
// Escape literal "${" as "$${" inside patch files.
// ==============================================================================

locals {
  patch_dir = "${path.module}/../../talos/patches"

  patch_vars = {
    cluster_vip         = var.cluster_vip
    node_network        = var.cluster_node_network
    cilium_version      = var.cilium_version
    gateway_api_version = var.gateway_api_version
    tailscale_authkey   = var.tailscale_authkey
    tailscale_routes    = join(",", var.tailscale_routes)
    installer_image     = local.talos_installer_image
    # Single source of truth for Cilium values: the same file Flux uses later.
    cilium_values = file("${path.module}/../../kubernetes/infrastructure/controllers/cilium/values.yaml")
  }

  # The tailscale patch is an ExtensionServiceConfig document; skip it when no key is set.
  skipped_patches = var.tailscale_authkey == "" ? ["05-tailscale.yaml"] : []

  rendered_patches = {
    for role in ["common", "controlplane", "worker"] : role => [
      for f in sort(tolist(fileset("${local.patch_dir}/${role}", "*.yaml"))) :
      templatefile("${local.patch_dir}/${role}/${f}", local.patch_vars)
      if !contains(local.skipped_patches, f)
    ]
  }

  config_patches_controller = concat(local.rendered_patches.common, local.rendered_patches.controlplane)
  config_patches_worker     = concat(local.rendered_patches.common, local.rendered_patches.worker)
}
