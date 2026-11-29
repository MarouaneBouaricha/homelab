# 3. Cilium Gateway API instead of Traefik

**Status:** accepted (supersedes the Traefik ingress)

## Context

Cilium was already the CNI, the kube-proxy replacement and the LoadBalancer
implementation. Traefik was a second component for ingress, configured through
Traefik-specific `Middleware` CRDs and path-prefix routing that broke apps
which don't support a sub-path.

## Decision

- Enable Cilium's Gateway API support (embedded Envoy) and remove Traefik.
- One shared `Gateway` with a wildcard certificate; each app gets a subdomain
  and an `HTTPRoute` in its own namespace.

## Consequences

- One fewer controller to run and upgrade; routing uses the Kubernetes
  standard API, portable to any other Gateway implementation.
- Gateway API CRDs must exist before Cilium starts, so the bootstrap Job
  installs them, and Flux keeps them up to date.
- Traefik-specific features (middleware chains, plugins) aren't available;
  Gateway API filters (redirects, header changes, mirroring) cover the
  homelab's needs.
