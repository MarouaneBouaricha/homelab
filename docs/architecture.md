# Architecture

![Architecture](diagrams/architecture.png)

## Hardware and VMs

One Proxmox host runs three Talos VMs:

| VM | Role | Disks | Address |
|---|---|---|---|
| `talos-controlplane-01` | control plane (etcd, API server) | OS | `192.168.1.60` |
| `talos-worker-01` | worker | OS + Longhorn data disk | `192.168.1.70` |
| `talos-worker-02` | worker | OS + Longhorn data disk | `192.168.1.71` |

The API server is reached on the virtual IP `192.168.1.50`, held by the
control plane through Talos' built-in VIP support. It's a single control plane
today; `controller_config.count = 3` turns it into an HA one (the VIP and etcd
need no other change).

## Two layers of automation

| | Terraform + Talos | Flux |
|---|---|---|
| Owns | VMs, OS config, etcd bootstrap, CNI bootstrap | everything inside Kubernetes |
| Source | `terraform/cluster`, `talos/` | `clusters/atlas`, `kubernetes/` |
| Runs | on demand (`terraform apply`) | continuously, every few minutes |
| Changes | node count, versions, kernel or OS settings | apps, charts, config |

The hand-off is Cilium: the bootstrap Job installs it with
[`kubernetes/infrastructure/controllers/cilium/values.yaml`](../kubernetes/infrastructure/controllers/cilium/values.yaml),
and Flux adopts the same Helm release, with the same file, for every later
change. There is one values file and no drift between the two.

## Flux layers

![Flux layers](diagrams/flux-layers.png)

Each box is a Flux `Kustomization` in [`clusters/atlas`](../clusters/atlas)
with `wait: true`, so a layer only starts once everything in the previous one
is healthy. This removes the classic "CRD not found" race: a `ClusterIssuer`
is only applied after cert-manager (and its CRDs) are running.

| Layer | Path | Contains |
|---|---|---|
| `gateway-api-crds` | upstream repo, pinned tag | Gateway API CRDs |
| `infra-controllers` | `kubernetes/infrastructure/controllers` | HelmReleases only |
| `infra-configs` | `kubernetes/infrastructure/configs` | custom resources for those controllers |
| `observability` | `kubernetes/observability` | metrics, logs, Grafana |
| `databases` | `kubernetes/databases` | shared Postgres cluster |
| `apps` | `kubernetes/apps` | user-facing apps |

Cluster-specific values (domain, IPs, bucket names) are not hard-coded: they
live in [`clusters/atlas/cluster-settings.yaml`](../clusters/atlas/cluster-settings.yaml)
and are injected as `${VAR}` by Flux post-build substitution. Forking the repo
for another cluster means editing that one file and the Terraform tfvars.

## Conventions

- One directory per component, holding its `namespace.yaml`, `repository.yaml`
  and `release.yaml` (values inline). Apps are one self-contained file.
- Every chart and image is pinned; Renovate opens PRs to bump them.
- Every app gets its own namespace and is exposed only through an `HTTPRoute`
  on the shared Gateway (`<name>.${CLUSTER_DOMAIN}`).
- Secrets are never in Git in plain text (see [secrets.md](secrets.md)).

## Decisions

The reasoning behind each tool choice is in [`adr/`](adr).
