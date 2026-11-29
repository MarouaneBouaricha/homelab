# 5. CloudNativePG with the barman-cloud plugin

**Status:** accepted

## Context

Several apps need PostgreSQL. Running one Postgres per app is wasteful on a
homelab, and hand-run databases have no failover or backups.

## Decision

- One shared CloudNativePG cluster with 3 instances, declarative roles
  (`managed.roles`) and `Database` resources per app.
- Backups through the barman-cloud CNPG-I plugin (`ObjectStore` +
  `ScheduledBackup` with `method: plugin`), which replaces the deprecated
  in-tree `barmanObjectStore`.
- Postgres volumes on a single-replica, `strict-local` Longhorn StorageClass:
  CNPG replicates at the database level, so Longhorn replicas would be redundant.

## Consequences

- Point-in-time recovery from S3, and automated failover that can be demoed
  live (`db-demo`).
- Each app is isolated by role and database, not by server; a noisy app can
  affect the others.
