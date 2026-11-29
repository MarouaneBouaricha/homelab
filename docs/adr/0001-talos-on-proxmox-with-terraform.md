# 1. Talos Linux on Proxmox, provisioned by Terraform

**Status:** accepted

## Context

The cluster runs on one physical machine. I want to rebuild it from scratch
reliably, and to spend time on Kubernetes rather than on OS maintenance.

## Decision

- Proxmox VE as hypervisor: VMs are cheap to recreate, and snapshots are a safety net.
- Talos Linux as node OS: immutable, minimal, managed only through an API
  (no SSH, no package manager), with upgrades as atomic image swaps.
- Terraform (`bpg/proxmox` + `siderolabs/talos`) drives both: VMs, machine
  configs built from small patch files, etcd bootstrap and a health gate,
  all in one `apply`.

## Consequences

- Node configuration is reviewable YAML (`talos/patches/*`), not shell history.
- Debugging uses `talosctl` (logs, dmesg, services) instead of SSH.
- Terraform state is sensitive (it holds the cluster CA), so it's kept in an
  encrypted S3 bucket, and `talos_machine_secrets` has `prevent_destroy`.
- Alternative considered: Sidero Omni (SaaS management), which is less
  educational and an external dependency.
