# 2. Flux with ordered layers

**Status:** accepted

## Context

The first version had a separate "CRDs" Kustomization pulling CRDs from
remote URLs, dev/prod overlays for a single cluster, and resources (issuers,
middlewares) applied in the same step as the controllers that define them.
Reconciles failed on fresh clusters with "no matches for kind".

## Decision

- One cluster, one entrypoint: `clusters/atlas`.
- Charts install their own CRDs (`crds: CreateReplace`); only Gateway API
  CRDs, which no chart owns, come from the upstream repo at a pinned tag.
- Split *controllers* (HelmReleases) from *configs* (their custom resources),
  then observability, databases and apps, chained with `dependsOn` +
  `wait: true`.
- Cluster-specific values in one ConfigMap (`cluster-settings`), injected
  with post-build substitution.

## Consequences

- A fresh cluster converges with no manual ordering.
- A failing layer blocks the layers after it, which makes the failure
  obvious (`flux get kustomizations`).
- No overlays: if a second cluster appears, it gets its own `clusters/<name>`
  and `cluster-settings`, reusing the same `kubernetes/` tree.
