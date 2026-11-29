# Bootstrap: from an empty Proxmox host to a running cluster

![Bootstrap sequence](diagrams/bootstrap.png)

## 0. Prerequisites

| Tool | Used for |
|---|---|
| Terraform >= 1.10 | VMs and Talos (S3 native locking needs 1.10) |
| talosctl, kubectl | cluster access |
| flux CLI | one-time bootstrap |
| sops + age | encrypting the few secrets kept in Git |
| task ([Taskfile](https://taskfile.dev)) | shortcuts used below |
| AWS account | S3 (state, backups) and Secrets Manager |
| Cloudflare zone | DNS-01 for the wildcard certificate |

Reserve on your LAN, outside the DHCP range: the API VIP (`.50`), the node IPs
(`.60`, `.70-.71`) and the LoadBalancer pool (`.80-.85`).

## 1. Terraform state bucket (once)

```bash
cd terraform/state-backend
terraform init && terraform apply
terraform output s3_bucket_name
```

## 2. Cluster

```bash
cd terraform/cluster
cp backend-config.example.hcl backend-config.hcl   # bucket from step 1
cp atlas-example.tfvars atlas.tfvars               # Proxmox creds, IPs, sizes
task tf:init
task tf:plan
task tf:apply        # ~10 min: VMs, Talos, etcd, Cilium; waits for health
task tf:kubeconfig   # writes ~/.kube/config and ~/.talos/config
kubectl get nodes -o wide   # all Ready, INTERNAL-IP on the LAN
```

## 3. Secrets

1. Create an age key and put its public key in [`.sops.yaml`](../.sops.yaml):

   ```bash
   age-keygen -o age.agekey     # git-ignored, back it up in a password manager
   ```

2. Fill and encrypt the two in-Git secrets:

   - `kubernetes/infrastructure/controllers/external-secrets/aws-credentials.sops.yaml`
     (IAM user with `secretsmanager:GetSecretValue` on `homelab/*` and `production/atlas-db/*`)
   - `kubernetes/infrastructure/controllers/tailscale-operator/oauth-secret.sops.yaml`

   ```bash
   task sops:encrypt
   ```

3. Create these entries in AWS Secrets Manager (JSON key/value):

   | Name | Keys | Used by |
   |---|---|---|
   | `homelab/cloudflare` | `api-token` | cert-manager DNS-01 |
   | `homelab/longhorn-backup` | `access-key-id`, `secret-access-key` | Longhorn backups |
   | `homelab/cnpg-backup` | `access-key-id`, `secret-access-key` | Postgres backups |
   | `production/atlas-db/inventory` | `username`, `password` | db-demo |
   | `production/atlas-db/billing` | `username`, `password` | db-demo |
   | `homelab/atlas-db/wikijs` | `username` (= `wikijs`), `password` | wiki.js |

4. Give Flux the age key:

   ```bash
   task flux:sops-key   # kubectl -n flux-system create secret generic sops-age --from-file=age.agekey
   ```

## 4. Flux

```bash
export GITHUB_TOKEN=...   # fine-grained PAT, contents + administration on this repo
task flux:bootstrap       # flux bootstrap github --path=clusters/atlas
flux get kustomizations --watch
```

Flux commits its own components to `clusters/atlas/flux-system/` and then
reconciles the layers in order. When `apps` is Ready:

- point `*.happybit.dpdns.org` at `192.168.1.80` (LAN DNS, or Cloudflare with a
  private IP record),
- approve the `atlas-homelab-lan` subnet route in the Tailscale admin console.

## Adopting the existing (hand-built) cluster

The running cluster predates this layout. Flux was never installed; Cilium and
External Secrets came from Helm, cert-manager, Longhorn and CloudNativePG from
plain manifests. This is how it was brought under Flux (November 2026).

1. **Terraform** (done): the worker rename is covered by a `moved` block and
   `talos_schematic_id` pins the existing image, so `task tf:plan` showed
   `0 to add, 5 to change, 0 to destroy`. The apply pinned kubelet and etcd to
   the LAN (nodes had registered their Tailscale `100.x` IPs), pinned the
   installer image, and ran the Cilium bootstrap Job, which only installed the
   Gateway API CRDs because the `cilium` Helm release already existed.
   Take an etcd snapshot first: `talosctl -n <cp-ip> etcd snapshot .local/etcd.db`.
   **Kubernetes upgrade** (done): the cluster ran 1.32.0 (EOL), and current
   Flux needs a recent Kubernetes (Flux 2.10 wants >= 1.35, 2.9 >= 1.34).
   Talos 1.11 runs up to 1.34, so it went one minor at a time:
   `talosctl upgrade-k8s --to 1.33.13`, then `--to 1.34.13` (dry-run first,
   etcd snapshot before each). No node reboots; control-plane pods and kubelets
   restart, and CNPG briefly reports a plugin error while the API server comes
   back. The finished `cilium-bootstrap` Job had to be deleted before each run
   (now handled by `ttlSecondsAfterFinished`). Flux 2.9 is bootstrapped; going
   to Kubernetes 1.35 (and Flux 2.10) needs a Talos upgrade first.
2. **Versions match**: every chart pinned here ships the version already
   running (cert-manager v1.21.2, Longhorn v1.12.1, CNPG 1.30.1, barman plugin
   v0.15.1), so adoption changes ownership, not software. Cilium goes from chart
   1.20.1 to 1.20.5 and gains Envoy, Gateway API and Hubble (pods roll once).
3. **Helm adoption**: Helm refuses to install over objects it didn't create.
   [`scripts/helm-adopt.sh`](../scripts/helm-adopt.sh) renders a chart the way
   Flux will and marks exactly the objects that already exist as owned by the
   release. Run it with `--dry-run` first:

   ```bash
   scripts/helm-adopt.sh cert-manager cert-manager https://charts.jetstack.io cert-manager v1.21.2 -- --set crds.enabled=true
   scripts/helm-adopt.sh longhorn longhorn-system https://charts.longhorn.io longhorn 1.12.1
   scripts/helm-adopt.sh cloudnative-pg cnpg-system https://cloudnative-pg.github.io/charts cloudnative-pg 0.29.1
   scripts/helm-adopt.sh plugin-barman-cloud cnpg-system https://cloudnative-pg.github.io/charts plugin-barman-cloud 0.8.1
   ```

   Cilium needs nothing: Flux upgrades the existing `cilium` release in place.
4. **CNPG and barman name differently**: the manifests run
   `cnpg-controller-manager` and `barman-cloud`, the charts `cloudnative-pg` and
   `plugin-barman-cloud`. The charts start their own deployment next to the old
   one (same leader-election lease, same version, Postgres pods untouched).
   Once both HelmReleases are Ready, delete the old ones:
   `kubectl -n cnpg-system delete deploy cnpg-controller-manager barman-cloud`
   (plus their now-unused ServiceAccount/RBAC).
5. **Safety nets**: stateful HelmReleases (Longhorn, CNPG, barman) carry
   `kustomize.toolkit.fluxcd.io/prune: disabled`, so removing them from git
   never triggers a `helm uninstall`. CNPG, barman and cert-manager CRDs are
   annotated `helm.sh/resource-policy: keep`; Longhorn refuses to uninstall
   while its `deleting-confirmation-flag` setting is `false`.

   Those nets were needed: on the first bootstrap the Longhorn adoption took
   longer than Helm's 5m default timeout, the "failed" install was remediated
   with `helm uninstall`, and only Longhorn's confirmation flag stopped it (the
   release was left in `uninstalling`, nothing was deleted). Cilium's upgrade
   also timed out although it had succeeded. Since then Longhorn and Cilium
   have `timeout: 15m`, and Longhorn, Cilium, CNPG and barman use
   `remediation.retries: 0` for install and upgrade: a failed release stops
   and waits instead of being uninstalled or rolled back.
6. **Leftovers to delete by hand** once Flux is green: the old
   `ClusterSecretStore`s `aws-secretsmanager` and `aws-secretsmanager-store`,
   the `reflector` release, and the empty `apps` and `observability` namespaces.
   External Secrets itself stays installed but unmanaged while it is parked
   (see [secrets.md](secrets.md)).
