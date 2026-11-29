# Secrets

> **Status: External Secrets is parked.** Every manifest that needs ESO or
> AWS Secrets Manager is commented out of its Flux kustomization and marked
> `MUTED` (`grep -rn MUTED kubernetes`). While it is parked:
> - CNPG role passwords and backup credentials use secrets that already exist
>   in the cluster (`inventory-db-secret`, `billing-db-secret`, `s3-credentials`).
> - The Cloudflare DNS-01 token is a SOPS secret for now (`configs/cert-manager/cloudflare-token.sops.yaml`).
> - Longhorn S3 backups, wiki.js and the DB demo are off.
> - The Tailscale operator is off until its OAuth client is filled in.
>
> To turn it back on, uncomment the `MUTED` entries and create the AWS entries
> listed below.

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

Step by step (decrypt, edit, add a secret, rotate the age key, lost-key
recovery): [operations.md](operations.md#secrets-with-sops).

[`.sops.yaml`](../.sops.yaml) encrypts only `data`/`stringData` of files named
`*.sops.yaml`, so diffs stay readable.

One-time setup (the private key never enters git; `*.agekey` is ignored):

```bash
age-keygen -o age.agekey            # prints the public key
# put that public key in .sops.yaml as the `age:` recipient
export SOPS_AGE_KEY_FILE=$PWD/age.agekey   # so sops can decrypt
task flux:sops-key                  # give Flux the same key (sops-age Secret)
```

Back up `age.agekey` in a password manager: without it the encrypted files
cannot be read, and Flux cannot reconcile the controllers layer.

Day to day:

```bash
sops edit kubernetes/infrastructure/controllers/external-secrets/aws-credentials.sops.yaml  # decrypts to an editor, re-encrypts on save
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
