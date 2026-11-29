# 4. SOPS for "secret zero", External Secrets for the rest

**Status:** accepted

## Context

The cluster already synced database passwords from AWS Secrets Manager with
External Secrets, but ESO's own AWS credentials were created by hand, as was
everything else that had to exist before ESO. Rebuilding meant remembering
those steps.

## Decision

- SOPS + age, decrypted natively by Flux, for the few secrets needed before
  ESO runs (ESO's AWS credentials, Tailscale OAuth client).
- External Secrets with one `ClusterSecretStore` for all other secrets.

## Consequences

- A rebuild needs exactly one manual secret: the age key.
- Application secrets are rotated in AWS, not in Git; Reloader restarts the
  consumers.
- Two mechanisms to understand; the rule for choosing between them is simple
  ("does it need to exist before ESO?").
- Alternative considered: SOPS only. It's simpler, but rotation becomes a
  commit, and the existing AWS-backed setup would be thrown away.
