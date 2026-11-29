# Secrets

Two tools, each with a clear job:

| | SOPS + age | External Secrets (ESO) |
|---|---|---|
| Where the secret lives | encrypted in this repo (`*.sops.yaml`) | AWS Secrets Manager |
| Decrypted by | Flux kustomize-controller (`sops-age` Secret) | ESO controller |
| Used for | secrets needed **before** ESO runs: ESO's own AWS credentials, the Tailscale operator OAuth client | everything else: Cloudflare token, backup credentials, database passwords |
| Rotation | re-encrypt and commit | change it in AWS, synced within minutes |

```
age key (only manual secret) --> Flux decrypts aws-credentials.sops.yaml
                                   --> ESO ClusterSecretStore "aws-secrets-manager"
                                         --> ExternalSecrets in every namespace
```

## Working with SOPS

[`.sops.yaml`](../.sops.yaml) encrypts only `data`/`stringData` of files named
`*.sops.yaml`, so diffs stay readable.

```bash
sops kubernetes/infrastructure/controllers/external-secrets/aws-credentials.sops.yaml  # edit in place
task sops:encrypt   # encrypt every *.sops.yaml that is still plain text
```

CI refuses any `*.sops.yaml` without SOPS metadata, and `gitleaks` scans every
push for leaked tokens.

## Adding a secret for an app

1. Create the entry in AWS Secrets Manager (JSON).
2. Add an `ExternalSecret` next to the app:

   ```yaml
   apiVersion: external-secrets.io/v1
   kind: ExternalSecret
   metadata: {name: myapp, namespace: myapp}
   spec:
     secretStoreRef: {kind: ClusterSecretStore, name: aws-secrets-manager}
     target: {name: myapp}
     dataFrom:
       - extract: {key: homelab/myapp}
   ```

3. Annotate the Deployment with `reloader.stakater.com/auto: "true"` so it
   restarts when the value changes.
