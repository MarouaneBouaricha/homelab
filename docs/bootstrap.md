# Bootstrap: from an empty Proxmox host to a running cluster

![Bootstrap sequence](diagrams/bootstrap.svg)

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

- point `*.happybit.qzz.io` at `192.168.1.80` (LAN DNS, or Cloudflare with a
  private IP record),
- approve the `atlas-homelab-lan` subnet route in the Tailscale admin console.

## Adopting the existing (hand-built) cluster

The running cluster predates this layout: cert-manager, Longhorn and
CloudNativePG were installed from plain manifests, and External Secrets and
Cilium with Helm. Before bootstrapping Flux on it:

1. **Terraform state**: the worker VMs were renamed in code. A `moved` block
   handles it, so just check `task tf:plan` shows **no replacements**. Pin
   `talos_schematic_id` to the current image ID in `atlas.tfvars`.
2. **Node IPs**: the nodes currently register their Tailscale `100.x` address.
   Applying the new Talos config (`common/06-pin-node-ip.yaml`) moves kubelet and
   etcd to the LAN. Apply to workers first, then the control plane, and
   check `kubectl get nodes -o wide` between each.
3. **Helm adoption**: Helm refuses to take over objects it didn't create. For
   each manifest-installed component (`cert-manager`, `longhorn`,
   `cloudnative-pg`), either reinstall it or label and annotate its objects:

   ```bash
   # example for cert-manager; repeat with the release name/namespace of each
   kubectl get all,cm,secret,sa,role,rolebinding,clusterrole,clusterrolebinding,crd,mutatingwebhookconfiguration,validatingwebhookconfiguration \
     -A -l app.kubernetes.io/instance=cert-manager -o name | while read r; do
       kubectl label  "$r" app.kubernetes.io/managed-by=Helm --overwrite
       kubectl annotate "$r" meta.helm.sh/release-name=cert-manager meta.helm.sh/release-namespace=cert-manager --overwrite
     done
   ```

   Longhorn's data survives a chart reinstall as long as the
   `longhorn-system` namespace and its CRDs are kept.
4. **Leftovers to delete by hand** once Flux is green: the old
   `ClusterSecretStore`s `aws-secretsmanager` and `aws-secretsmanager-store`,
   the `reflector` release, and the `apps` and `observability` namespaces.
