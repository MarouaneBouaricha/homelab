# Day-2 operations

How to run Atlas after it is built: daily checks, making changes, secrets
(SOPS), upgrades, backups, and what to do when something breaks. Commands are
PowerShell from the repo root (the Taskfile tasks work from any shell).

- [Tools and access](#tools-and-access)
- [Daily check](#daily-check)
- [Making a change](#making-a-change)
- [Secrets with SOPS](#secrets-with-sops)
- [Upgrades](#upgrades)
- [Backups and restore](#backups-and-restore)
- [Troubleshooting](#troubleshooting)
- [Credentials inventory](#credentials-inventory)
- [Parked features](#parked-features)

## Tools and access

| Tool | Version | Where |
|---|---|---|
| `kubectl` | any recent | kubeconfig from `terraform output -raw kubeconfig` |
| `flux` | **2.9.x** (matches the cluster; 2.10+ needs Kubernetes 1.35) | `.\.local\bin\flux.exe` |
| `talosctl` | **1.11.x** (matches the nodes) | `.\.local\bin\talosctl.exe` |
| `terraform` | >= 1.10 | `scoop install terraform` |
| `sops`, `age` | sops 3.13+, age 1.3+ | `scoop install sops`, `winget install FiloSottile.age` |
| `gh` | any | `scoop install gh` |

Run them as `.\.local\bin\flux.exe ...`: in PowerShell a path without the
leading `.\` is read as a module name. `.local/` is git-ignored. Recreate the Talos client config from Terraform
state whenever it is missing (it contains the cluster's admin certificate):

```powershell
terraform -chdir=terraform/cluster output -raw talosconfig > .local/talosconfig
$env:TALOSCONFIG = "$PWD\.local\talosconfig"
```

Nodes: control plane `192.168.1.60` (VIP `192.168.1.50`), workers
`192.168.1.70` and `192.168.1.71`. Always pass nodes explicitly to `talosctl`;
auto-discovery can still list the nodes' Tailscale addresses.

## Daily check

1. **GitHub**: every commit on `main` gets a check or cross per Flux layer
   (`kustomization/<layer>/...` commit statuses). A cross is the first thing
   to look at.
2. **Flux**:

   ```powershell
   .\.local\bin\flux.exe get kustomizations
   .\.local\bin\flux.exe get helmreleases -A --status-selector ready=false
   .\.local\bin\flux.exe events -A --types=Warning
   ```

3. **Alerts**: Grafana (`https://grafana.happybit.dpdns.org`) or Alertmanager.
   `FluxReconciliationFailing`, `FluxReconciliationStuck` and
   `FluxResourceSuspended` cover Flux; kube-prometheus-stack ships the usual
   node, etcd and workload alerts. No receiver is configured yet, so nothing
   is pushed to you.
4. **Cluster** (weekly is enough):

   ```powershell
   .\.local\bin\talosctl.exe -n 192.168.1.60 -e 192.168.1.60 health `
     --control-plane-nodes 192.168.1.60 --worker-nodes 192.168.1.70,192.168.1.71
   kubectl -n database get cluster atlas-db-cluster
   kubectl -n longhorn-system get volumes.longhorn.io
   ```

Grafana admin password:

```powershell
kubectl -n monitoring get secret kube-prometheus-stack-grafana -o jsonpath='{.data.admin-password}' |
  ForEach-Object { [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($_)) }
```

## Making a change

Everything in-cluster comes from `main`. Do not `kubectl apply` or `edit`
resources Flux owns: Flux reverts them on the next reconcile.

1. Branch, change the manifests, run `task validate` (or
   `bash scripts/validate.sh`).
2. Open a PR. CI runs the same validation plus Terraform checks and gitleaks.
3. Merge. Flux picks it up within a minute; to apply now:

   ```powershell
   .\.local\bin\flux.exe reconcile source git flux-system
   .\.local\bin\flux.exe reconcile kustomization <layer>
   ```

4. Watch the commit status on GitHub, or `flux get kustomizations --watch`.

Layer order (each waits for the previous one to be healthy):
`gateway-api-crds` -> `infra-controllers` -> `infra-configs` ->
`observability` -> `observability-configs` -> `databases` -> `apps`.
A resource goes in the layer **after** the one that installs its CRD.

**Adding an app**: one file `kubernetes/apps/<app>/<app>.yaml` (Namespace,
workload, Service, HTTPRoute on `<name>.${CLUSTER_DOMAIN}` with parentRef
`{name: atlas-gateway, namespace: gateway, sectionName: https}`), listed in
`kubernetes/apps/kustomization.yaml`. Pin the image tag.

**Pausing Flux** on one object (for a manual fix or an incident):

```powershell
.\.local\bin\flux.exe suspend helmrelease <name> -n <namespace>
.\.local\bin\flux.exe resume helmrelease <name> -n <namespace>
```

`FluxResourceSuspended` fires after 2 hours so nothing stays paused by accident.

## Secrets with SOPS

### How it works

- Files named `*.sops.yaml` under `kubernetes/` are encrypted with
  [age](https://age-encryption.org). `.sops.yaml` holds the rules: only
  `data`/`stringData` values are encrypted, so names and metadata stay
  readable in diffs.
- The **public** key (recipient) is in `.sops.yaml`. The **private** key is
  `age.agekey` in the repo root (git-ignored, backed up in the password
  manager) and, for Flux, the `sops-age` Secret in `flux-system`.
- Flux decrypts while applying (`decryption.provider: sops` on the layers).
  The cluster only ever stores the decrypted Kubernetes Secret.
- CI fails if a `*.sops.yaml` file is committed without its `sops:` block.

Current files:

| File | Secret | Used by |
|---|---|---|
| `configs/cert-manager/cloudflare-token.sops.yaml` | `cert-manager/cloudflare-api-token` | Let's Encrypt DNS-01 |
| `configs/flux/github-token.sops.yaml` | `flux-system/github-token` | Flux commit statuses |
| `controllers/external-secrets/aws-credentials.sops.yaml` | `external-secrets/aws-credentials` | parked |
| `controllers/tailscale-operator/oauth-secret.sops.yaml` | `tailscale/operator-oauth` | parked |

### Point sops at the key

Per shell:

```powershell
$env:SOPS_AGE_KEY_FILE = "$PWD\age.agekey"
$env:EDITOR = "notepad"   # or "code --wait"
```

Or once for good: copy the key to sops' default location,
`$env:APPDATA\sops\age\keys.txt`.

### Decrypt and read

```powershell
# Whole file to the terminal (prints secrets: mind screen sharing and logs)
sops --decrypt kubernetes/infrastructure/configs/flux/github-token.sops.yaml

# One value
sops --decrypt --extract '["stringData"]["token"]' kubernetes/infrastructure/configs/flux/github-token.sops.yaml

# Only check that it decrypts (no output)
sops --decrypt kubernetes/infrastructure/configs/flux/github-token.sops.yaml > $null; $?
```

Never write a decrypted copy into the repo (`*.dec.yaml` and `*.secret.yaml`
are git-ignored as a safety net, not as a place to keep them).

What the cluster actually has (same value, from the live Secret):

```powershell
kubectl -n flux-system get secret github-token -o jsonpath='{.data.token}' |
  ForEach-Object { [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($_)) }
```

### Change a value

```powershell
sops edit kubernetes/infrastructure/configs/cert-manager/cloudflare-token.sops.yaml
```

sops decrypts into the editor and re-encrypts when it closes. Commit, PR,
merge; Flux updates the Secret. Pods that read it at start-up need a restart
(or the `reloader.stakater.com/auto: "true"` annotation on their workload).

### Add a new secret

```powershell
# 1. Write it in plain text, named *.sops.yaml, under kubernetes/
#    (apiVersion v1, kind Secret, stringData: ...)
# 2. Encrypt in place
sops --encrypt --in-place kubernetes/<layer>/<path>/my-secret.sops.yaml   # or: task sops:encrypt
# 3. Confirm, then list it in that layer's kustomization.yaml
Select-String -Path kubernetes/<layer>/<path>/my-secret.sops.yaml -Pattern '^sops:'
```

The layer's Flux Kustomization must have `decryption` (`infra-controllers` and
`infra-configs` do). Prefer creating the file with a placeholder, encrypting
it, then filling in the real value with `sops edit`, so the plaintext never
touches the disk.

### Rotate a credential

Create the new token at the provider, `sops edit` it in, merge, check the
consumer works, then revoke the old token at the provider.

### Rotate the age key

Do it if the private key may have leaked, or to add a second key (for example
a recovery key kept offline).

```powershell
age-keygen -o age-new.agekey          # prints the new public key
```

1. In `.sops.yaml`, set `age:` to `<old-public-key>,<new-public-key>`.
2. Re-wrap every file for the new recipients (values stay the same):
   ```powershell
   git ls-files '*.sops.yaml' | Where-Object { $_ -ne '.sops.yaml' } | ForEach-Object { sops updatekeys -y $_ }
   ```
3. Give Flux the new key (the Secret holds one key file; both keys work while
   both recipients are listed):
   ```powershell
   kubectl -n flux-system create secret generic sops-age --from-file=age.agekey=age-new.agekey --dry-run=client -o yaml | kubectl apply -f -
   ```
4. Merge, check every layer reconciles, then remove the old public key from
   `.sops.yaml`, run `updatekeys` again, merge, and replace `age.agekey` with
   the new file. Update the password manager backup.

If the old key leaked, also rotate the credentials themselves: everyone with
the old key and the git history can decrypt the old values.

### Lost the private key

The encrypted files cannot be recovered. Generate a new key, put each
credential back from its provider (Cloudflare, GitHub, ...) with fresh
placeholder files, and update `sops-age` in the cluster. The running cluster
keeps working meanwhile (its Secrets are already decrypted).

## Upgrades

### Renovate

`renovate.json` is ready but Renovate is not active until the
[Renovate GitHub app](https://github.com/apps/renovate) is installed on the
repo. It then opens PRs for charts, images and Terraform-pinned versions;
Cilium and Gateway API are grouped because they are pinned in two places.
Major updates get the `major-update` label: read the release notes first.

### Helm charts

Merge the PR and watch the HelmRelease. Longhorn, Cilium, CloudNativePG and
the barman plugin run with `remediation.retries: 0`: a failed install or
upgrade **stops and waits** (no automatic uninstall or rollback; Longhorn
cannot be downgraded and a CNI rollback restarts every agent). After fixing
the cause in git:

```powershell
.\.local\bin\flux.exe reconcile helmrelease <name> -n <namespace> --force
```

Cilium: bump `controllers/cilium/release.yaml` **and** `cilium_version` in
`terraform/cluster/variables.tf` together (the Terraform copy is only used to
bootstrap a new cluster).

### Kubernetes (one minor version at a time)

```powershell
$t = ".\.local\bin\talosctl.exe"
& $t -n 192.168.1.60 -e 192.168.1.60 etcd snapshot ".local/etcd-before-k8s.db"
& $t -n 192.168.1.60 -e 192.168.1.60 upgrade-k8s --to 1.35.x --dry-run
& $t -n 192.168.1.60 -e 192.168.1.60 upgrade-k8s --to 1.35.x
```

No node reboots: control-plane pods and kubelets restart one by one. For a
minute the scheduler/controller-manager may crash-loop and CNPG may report a
plugin error while the API server restarts; both clear on their own. Then set
`kubernetes_version` in `atlas.tfvars` and the default in `variables.tf`, so
the next `tf:apply` doesn't revert it (`task tf:plan` should only show
in-place Talos config updates). Check the Talos support matrix first: Talos
1.11 runs up to Kubernetes 1.34.

### Talos

1. Bump `talos_version` in `atlas.tfvars` (and `variables.tf`), `task tf:plan`.
   Expect the image download to be replaced and the machine configs updated
   in place. **No VM may be replaced**: the VMs ignore the boot image after
   creation (`lifecycle.ignore_changes` in `proxmox_nodes.tf`). Apply.
2. Upgrade the nodes one at a time, workers first, with the installer image of
   the cluster's schematic (keeps the tailscale/iscsi extensions):

   ```powershell
   $id = terraform -chdir=terraform/cluster output -raw talos_schematic_id
   $img = "factory.talos.dev/nocloud-installer/${id}:v1.12.x"
   & $t -n 192.168.1.70 -e 192.168.1.60 upgrade --image $img
   # wait: kubectl get nodes; Longhorn volumes healthy; then .71, then .60
   ```

3. Take an etcd snapshot before the control plane. Afterwards update the
   local `talosctl` to the same version.

### Flux

The CLI version decides the controller version. Download the matching
`flux.exe` into `.local\bin`, check `flux check --pre`, then re-run the
bootstrap command from [bootstrap.md](bootstrap.md) (it upgrades in place and
commits the new `gotk-components.yaml`). Flux 2.10+ needs Kubernetes 1.35.

### Terraform providers

Renovate bumps them; read the plan carefully (`task tf:plan`) and never apply
a plan that replaces a VM or `talos_machine_secrets`.

## Backups and restore

| What | How | Where |
|---|---|---|
| etcd (whole cluster state) | `talosctl etcd snapshot`, by hand before risky changes | `.local/*.db` (copy them off the workstation) |
| PostgreSQL | CNPG barman plugin: WAL archiving + daily base backup 02:00 | S3 `CNPG_BACKUP_BUCKET`, 14 days |
| Longhorn volumes | parked (needs S3 credentials) | - |
| Git, Terraform state | GitHub, S3 state bucket | - |
| age key | password manager | - |

Check PostgreSQL backups:

```powershell
kubectl -n database get backups.postgresql.cnpg.io --sort-by=.metadata.creationTimestamp
kubectl -n database get cluster atlas-db-cluster -o jsonpath='{.status.conditions[?(@.type=="ContinuousArchiving")].status}'
```

On-demand backup:

```powershell
kubectl cnpg backup atlas-db-cluster -n database --method plugin --plugin-name barman-cloud.cloudnative-pg.io
```

(needs the `cnpg` kubectl plugin; or apply a `Backup` resource with the same
fields).

Restore PostgreSQL: create a **new** `Cluster` with `bootstrap.recovery`
pointing at the `s3-store` ObjectStore (optionally a `recoveryTarget` time),
check it, then switch the apps over. Never restore over the running cluster.
See the CNPG barman-cloud plugin docs, "Recovery".

Restore etcd (whole cluster, last resort):
`talosctl -n 192.168.1.60 bootstrap --recover-from=.local/<snapshot>.db`
on a control plane whose etcd was reset; read the Talos "Disaster recovery"
guide first.

## Troubleshooting

**A layer is stuck "Reconciliation in progress".** It is waiting on a health
check. Find out on what:

```powershell
kubectl -n flux-system get events --field-selector involvedObject.name=<layer> --sort-by=.lastTimestamp
```

Typical: a resource that can never become ready (a missing Secret, a
ClusterIssuer without its token). Pushing a fix cancels the running check
(`CancelHealthCheckOnNewRevision`); layers time out after 5 minutes (15 for
controllers/observability) and retry every minute.

**A HelmRelease failed.** `flux get helmreleases -A`, then
`kubectl -n <ns> describe helmrelease <name>` for the Helm error. Timeouts on
first install of big charts are the usual cause (Longhorn and Cilium have 15m).
Fix in git, then `flux reconcile helmrelease <name> -n <ns> --force`.

**"Could not determine release state ... 'uninstalling'".** A previous
uninstall was blocked half-way (Longhorn blocks uninstalls while
`deleting-confirmation-flag` is false, which is what protects its volumes).
Suspend the HelmRelease, check the objects and volumes are intact, delete
only the stuck Helm release record
(`kubectl -n <ns> delete secret sh.helm.release.v1.<name>.v<N>`) and any failed
uninstall Job, then resume: Helm re-adopts the existing objects.

**Certificate not issued.** `kubectl get certificate,challenges -A`. "Found no
Zones" means the Cloudflare token can't see the zone: it needs **Zone - Zone -
Read** and **Zone - DNS - Edit** on it, and the domain must be delegated to
Cloudflare. A challenge stuck on cleanup for a zone that no longer exists can
be released by removing its finalizer.

**An app doesn't load by name.** `nslookup <app>.happybit.dpdns.org` must
return `192.168.1.80` (Cloudflare record `*.happybit.dpdns.org`, DNS only).
Test the Gateway directly with
`curl.exe -I --resolve <host>:443:192.168.1.80 https://<host>/`.
`ipconfig /flushdns` after DNS changes; some routers block public names that
resolve to private IPs (DNS rebinding protection).

**A node is NotReady.**
`talosctl -n <ip> -e 192.168.1.60 dmesg`, `services`, `logs kubelet`. Reboot
with `talosctl -n <ip> -e 192.168.1.60 reboot`; one node at a time.

**Decryption errors in a layer** ("failed to decrypt"): the `sops-age`
Secret is missing or doesn't match a recipient in `.sops.yaml`; recreate it
with `task flux:sops-key`.

## Credentials inventory

| Credential | Scope | Lives in | Rotate |
|---|---|---|---|
| age private key | decrypts every `*.sops.yaml` | `age.agekey`, `flux-system/sops-age`, password manager | [above](#rotate-the-age-key) |
| Cloudflare API token | Zone Read + DNS Edit, `happybit.dpdns.org` | `cloudflare-token.sops.yaml` | Cloudflare dashboard |
| GitHub fine-grained PAT | this repo, Commit statuses read/write | `github-token.sops.yaml` | GitHub settings (set an expiry reminder) |
| Flux deploy key | read/write to this repo | GitHub deploy keys, `flux-system/flux-system` | re-run bootstrap |
| Tailscale auth key | node registration | `atlas.tfvars` (git-ignored) | Tailscale admin |
| Proxmox credentials | VM management | `atlas.tfvars` (git-ignored) | Proxmox |
| AWS credentials (workstation) | Terraform state, CNPG backups | your AWS profile; `database/s3-credentials` (manual) | AWS IAM |
| Talos admin cert | full cluster admin | Terraform state, `.local/talosconfig` | `talosctl config new` / regenerate |

## Parked features

Commented out with `MUTED` (`git grep -n MUTED kubernetes`); see
[secrets.md](secrets.md):

- External Secrets (+ its ClusterSecretStore and every ExternalSecret)
- Tailscale operator and the `atlas-lan` Connector (needs an OAuth client)
- wiki.js and db-demo (their DB credentials came from External Secrets)
- Longhorn S3 backups (needs S3 credentials)

To bring one back: provide its secret (SOPS file or External Secrets),
uncomment its entries in the kustomizations, and merge.
