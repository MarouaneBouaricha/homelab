# Atlas: a GitOps homelab on Talos, Proxmox and Flux

A small Kubernetes cluster that lives on my desk, built the way production
platforms are built: immutable OS, infrastructure as code, everything in Git,
nothing applied by hand. This repo is both the source of truth for the cluster
and a write-up of what I learned building it.

![Architecture](docs/diagrams/architecture.png)

## Stack

| Layer | Tool | Why |
|---|---|---|
| Hypervisor | [Proxmox VE](https://www.proxmox.com) | Free, API-driven VMs on one box |
| Provisioning | [Terraform](https://www.terraform.io) (`bpg/proxmox`, `siderolabs/talos`) | VMs, machine configs and bootstrap in one `apply` |
| OS | [Talos Linux](https://www.talos.dev) | Immutable, API-only Kubernetes OS: no SSH, no drift |
| GitOps | [Flux](https://fluxcd.io) | Reconciles `clusters/atlas` in layered, ordered steps |
| Networking | [Cilium](https://cilium.io) | eBPF CNI, kube-proxy replacement, L2 LoadBalancer, **Gateway API**, Hubble |
| TLS | [cert-manager](https://cert-manager.io) | Let's Encrypt wildcard cert via Cloudflare DNS-01 |
| Secrets | [SOPS](https://github.com/getsops/sops) + age, [External Secrets](https://external-secrets.io) | Encrypted "secret zero" in Git, everything else from AWS Secrets Manager |
| Storage | [Longhorn](https://longhorn.io) | Replicated block storage on a dedicated worker disk, backups to S3 |
| Database | [CloudNativePG](https://cloudnative-pg.io) + barman-cloud plugin | 3-instance Postgres with failover, PITR backups to S3 |
| Observability | kube-prometheus-stack, Loki, Alloy | Metrics, dashboards, alerts and logs |
| Remote access | [Tailscale](https://tailscale.com) | Talos extension per node + in-cluster subnet router |
| Updates | [Renovate](https://docs.renovatebot.com) | PRs for every chart, image and provider bump |

## Repository layout

```
clusters/atlas/        Flux entrypoint: layer Kustomizations + cluster-settings
kubernetes/
  infrastructure/
    controllers/       layer 1: Helm charts (bring their CRDs)
    configs/           layer 2: issuers, gateway, IP pool, secret store, ...
  observability/       layer 3a: Prometheus, Grafana, Loki, Alloy
  databases/           layer 3b: CloudNativePG cluster, roles, backups
  apps/                layer 4: linkding, uptime-kuma, wiki.js, db-demo
talos/                 Image Factory schematic + machine config patches
terraform/
  state-backend/       one-time S3 bucket for Terraform state
  cluster/             Proxmox VMs + Talos config + bootstrap
docs/                  how and why, with diagrams and ADRs
```

## How it fits together

1. **Terraform** creates the VMs on Proxmox, renders every patch in
   [`talos/patches`](talos/patches) into the Talos machine configs, bootstraps
   etcd and waits for the cluster to be healthy.
2. During bootstrap, a Talos inline Job installs the **Gateway API CRDs and
   Cilium**, so the nodes become Ready without any manual step.
3. **Flux** is bootstrapped once on [`clusters/atlas`](clusters/atlas) and from
   then on applies everything else in dependency order:

![Flux layers](docs/diagrams/flux-layers.png)

Apps get a subdomain on one shared Gateway (`links.`, `status.`, `wiki.`,
`grafana.`...). The Gateway's IP is announced on the LAN by Cilium and reached
remotely through the Tailscale subnet router.

## Quick start

```bash
task tf:init tf:apply        # VMs, Talos, Cilium        (docs/bootstrap.md)
task flux:bootstrap          # GitOps takes over from here
task validate                # what CI runs on every PR
```

Full walkthrough, prerequisites and the list of secrets to create:
**[docs/bootstrap.md](docs/bootstrap.md)**.

## Docs

- [Architecture](docs/architecture.md): layers, dependency graph, design choices
- [Bootstrap](docs/bootstrap.md): from an empty Proxmox host to a running cluster
- [Day-2 operations](docs/operations.md): daily checks, changes, SOPS secrets, upgrades, backups, troubleshooting
- [Networking](docs/networking.md): Cilium, L2 LB, Gateway API, Tailscale
- [Storage and databases](docs/storage.md): Longhorn, CloudNativePG, backups
- [Secrets](docs/secrets.md): SOPS + age and External Secrets
- [Observability](docs/observability.md): metrics, logs, dashboards
- [Decision records](docs/adr): why each tool was chosen
- [Diagrams](docs/diagrams/README.md): how to edit and re-export them
