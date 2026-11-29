// ==============================================================================
// Talos image (Image Factory)
// ==============================================================================

# Registers ../../talos/schematic.yaml (system extensions) with the Image Factory.
# Skipped when var.talos_schematic_id pins an existing image.
resource "talos_image_factory_schematic" "this" {
  count     = var.talos_schematic_id == null ? 1 : 0
  schematic = file("${path.module}/../../talos/schematic.yaml")
}

resource "proxmox_virtual_environment_download_file" "talos_nocloud_image" {
  content_type            = "iso"
  datastore_id            = "local"
  node_name               = var.proxmox_node_name
  file_name               = "talos-${var.talos_version}-nocloud-amd64.img"
  url                     = local.talos_image_url
  decompression_algorithm = "gz"
  overwrite               = false
  overwrite_unmanaged     = true
}

// ==============================================================================
// Control plane VMs
// ==============================================================================

resource "proxmox_virtual_environment_vm" "control_plane" {
  count           = var.controller_config.count
  name            = "${var.prefix}-${local.controller_nodes[count.index].name}"
  tags            = sort(["talos", "control_plane", "terraform"])
  stop_on_destroy = true
  node_name       = var.proxmox_node_name
  on_boot         = true

  cpu {
    cores = var.controller_config.cpu
    type  = "x86-64-v2-AES"
  }

  memory {
    dedicated = var.controller_config.memory
  }

  agent {
    enabled = true
  }

  network_device {
    bridge = var.proxmox_network_bridge
  }

  disk {
    datastore_id = var.controller_config.os_disk.datastore
    file_id      = proxmox_virtual_environment_download_file.talos_nocloud_image.id
    file_format  = "raw"
    interface    = "virtio0"
    size         = var.controller_config.os_disk.size
    discard      = "on"
  }

  operating_system {
    type = "l26"
  }

  initialization {
    ip_config {
      ipv4 {
        address = "${local.controller_nodes[count.index].address}/${local.node_prefix_length}"
        gateway = var.cluster_node_network_gateway
      }
    }
  }

  # The image only matters when a VM is created. Talos is upgraded in place
  # (talosctl upgrade), so a new talos_version must not recreate the OS disk.
  lifecycle {
    ignore_changes = [disk[0].file_id]
  }
}

// ==============================================================================
// Worker VMs (OS disk + dedicated Longhorn data disk)
// ==============================================================================

moved {
  from = proxmox_virtual_environment_vm.talos_worker_01
  to   = proxmox_virtual_environment_vm.worker
}

resource "proxmox_virtual_environment_vm" "worker" {
  depends_on      = [proxmox_virtual_environment_vm.control_plane]
  count           = var.worker_config.count
  name            = "${var.prefix}-${local.worker_nodes[count.index].name}"
  tags            = sort(["talos", "worker", "terraform"])
  stop_on_destroy = true
  node_name       = var.proxmox_node_name
  on_boot         = true

  cpu {
    cores = var.worker_config.cpu
    type  = "x86-64-v2-AES"
  }

  memory {
    dedicated = var.worker_config.memory
  }

  agent {
    enabled = true
  }

  network_device {
    bridge = var.proxmox_network_bridge
  }

  # OS disk (Talos image). Workers use SCSI so the data disk is /dev/sdb.
  disk {
    datastore_id = var.worker_config.os_disk.datastore
    interface    = "scsi0"
    file_id      = proxmox_virtual_environment_download_file.talos_nocloud_image.id
    file_format  = "raw"
    size         = var.worker_config.os_disk.size
    discard      = "on"
  }

  # Data disk mounted at /var/lib/longhorn (talos/patches/worker)
  disk {
    datastore_id = var.worker_config.longhorn_disk.datastore
    interface    = "scsi1"
    file_format  = "raw"
    size         = var.worker_config.longhorn_disk.size
    discard      = "on"
  }

  operating_system {
    type = "l26"
  }

  initialization {
    ip_config {
      ipv4 {
        address = "${local.worker_nodes[count.index].address}/${local.node_prefix_length}"
        gateway = var.cluster_node_network_gateway
      }
    }
  }

  # The image only matters when a VM is created. Talos is upgraded in place
  # (talosctl upgrade), so a new talos_version must not recreate the OS disk.
  lifecycle {
    ignore_changes = [disk[0].file_id]
  }
}
