# Storage and databases

## Longhorn

Each worker VM has a second disk (`scsi1`, `/dev/sdb`) that Talos mounts at
`/var/lib/longhorn` ([patch](../talos/patches/worker/00-mount-longhorn-disk.yaml)).
Longhorn turns those disks into replicated block storage.

| StorageClass | Replicas | Use |
|---|---|---|
| `longhorn` | 2, one per worker | apps that don't replicate themselves |
| `longhorn-cnpg` (default) | 1, `strict-local`, on the node the pod is scheduled to | Postgres: CloudNativePG already keeps 3 copies |

Talos needs the `iscsi-tools` and `util-linux-tools` extensions for Longhorn
(see [`talos/schematic.yaml`](../talos/schematic.yaml)), and the namespace runs
with the `privileged` Pod Security level.

**Backups**: volumes in the `default` group are backed up nightly to
`s3://LONGHORN_BACKUP_BUCKET` (7 kept) by a `RecurringJob`
([configs/longhorn](../kubernetes/infrastructure/configs/longhorn/longhorn.yaml)).
Restore from the Longhorn UI (`https://longhorn.<domain>`). The UI has no
authentication, so keep it LAN/tailnet-only.

The disk is dedicated to Longhorn, so none of it is reserved
(`storageReservedPercentageForDefaultDisk: 0`) and volumes may be scheduled up to twice its
size (`storageOverProvisioningPercentage: 200`); a 5% minimum-available gate stops new
placement before the disk is completely full
([release](../kubernetes/infrastructure/controllers/longhorn/release.yaml)). When the VM disk
grows, grow the partition and the XFS filesystem online, on each worker (the manager pods
carry the tools and see the host devices):

```bash
kubectl -n longhorn-system exec longhorn-manager-<pod> -- sh -c \
  "echo ',+' | sfdisk -N 1 --force --no-reread /dev/sdb; partx -u /dev/sdb; xfs_growfs /var/lib/longhorn"
```

The percentage settings only apply to disks created afterwards; an existing node disk keeps
its own `spec.disks.<disk>.storageReserved`, which must be set to `0` by hand.

> `machine.disks` is deprecated since Talos 1.10. Moving to `UserVolumeConfig`
> re-partitions the disk, so do it per node: drain, evict the Longhorn
> replicas, switch the patch, re-apply, then let Longhorn rebuild.

## CloudNativePG

One shared cluster, `atlas-db-cluster` ([manifests](../kubernetes/databases)):

- 3 instances (1 primary, 2 streaming replicas) spread over the nodes, with
  automatic failover. Apps use `atlas-db-cluster-rw.database.svc:5432`.
- **Declarative roles and databases**: each app gets its own role
  (`spec.managed.roles`) and `Database` resource. Passwords come from AWS
  Secrets Manager through External Secrets. The `cnpg.io/reload` label makes
  CNPG apply a rotated password without a restart.
- **Backups**: the [barman-cloud CNPG-I plugin](https://github.com/cloudnative-pg/plugin-barman-cloud)
  archives every WAL segment and takes a daily base backup to
  `s3://CNPG_BACKUP_BUCKET`, kept for 14 days. That allows point-in-time recovery.

Handy commands (with the [`kubectl cnpg`](https://cloudnative-pg.io/documentation/current/kubectl-plugin/) plugin):

```bash
kubectl cnpg status atlas-db-cluster -n database
kubectl cnpg backup atlas-db-cluster -n database --method plugin --plugin-name barman-cloud.cloudnative-pg.io
kubectl cnpg promote atlas-db-cluster atlas-db-cluster-2 -n database   # watch db-demo survive it
```

To give a new app a database: add a role in `cluster.yaml`, a `Database` in
`databases.yaml`, an `ExternalSecret` in `roles.yaml`, and the same
`ExternalSecret` in the app's namespace.
