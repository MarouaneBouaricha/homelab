# Copy to atlas.tfvars (git-ignored) and adjust.
proxmox_endpoint = "https://192.168.1.10:8006/api2/json"
proxmox_username = "terraform@pve"
proxmox_password = "change-me"

cluster_name           = "atlas-homelab"
prefix                 = "talos"
proxmox_node_name      = "server1"
proxmox_network_bridge = "vmbr0"

talos_version      = "v1.11.3"
kubernetes_version = "1.34.13"
# Pin an existing image so running VMs are not recreated. Omit for a fresh
# cluster: the ID is then built from talos/schematic.yaml.
# talos_schematic_id = "077514df2c1b6436460bc60faabc976687b16193b8a1290fda4366c69024fec2"

cluster_node_network                          = "192.168.1.0/24"
cluster_node_network_gateway                  = "192.168.1.1"
cluster_vip                                   = "192.168.1.50"
cluster_node_network_first_controller_hostnum = 60
cluster_node_network_first_worker_hostnum     = 70

# Node-level tailnet access (Talos tailscale extension). Optional.
# tailscale_authkey = "tskey-auth-..."
# tailscale_routes  = ["192.168.1.0/24"]

controller_config = {
  count  = 1
  cpu    = 2
  memory = 6144
  os_disk = {
    size      = 20
    datastore = "local-lvm"
  }
}

worker_config = {
  count  = 2
  cpu    = 2
  memory = 4096
  os_disk = {
    size      = 20
    datastore = "local-lvm"
  }
  longhorn_disk = {
    size      = 40
    datastore = "local-lvm"
  }
}
