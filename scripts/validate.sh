#!/usr/bin/env bash
# Validates everything Flux would apply. Used by `task validate` and CI.
#   - every Flux path builds with kustomize
#   - every rendered object matches its JSON schema (kubeconform + CRD catalog)
#   - every *.sops.yaml is actually encrypted
set -euo pipefail

cd "$(dirname "$0")/.."

FLUX_PATHS=(
  clusters/atlas
  kubernetes/infrastructure/controllers
  kubernetes/infrastructure/configs
  kubernetes/observability
  kubernetes/observability-configs
  kubernetes/databases
  kubernetes/apps
)

KUBECONFORM_FLAGS=(
  -strict
  -summary
  -ignore-missing-schemas
  -schema-location default
  -schema-location 'https://raw.githubusercontent.com/datreeio/CRDs-catalog/main/{{.Group}}/{{.ResourceKind}}_{{.ResourceAPIVersion}}.json'
  # SOPS-encrypted Secrets carry a `sops:` block that is not part of the schema
  -skip Secret
)

# Emulate Flux postBuild.substituteFrom: replace ${VAR} with the values from
# cluster-settings, otherwise schema patterns (hostnames etc.) reject the
# placeholders. Unknown ${...} (Grafana, shell) are left untouched.
SUBST_ARGS=()
while IFS= read -r line; do
  key="${line%%:*}"
  value="${line#*: }"; value="${value%\"}"; value="${value#\"}"
  SUBST_ARGS+=(-e "s|\\\${${key}}|${value}|g")
done < <(sed -n '/^data:/,$p' clusters/atlas/cluster-settings.yaml | sed -n 's/^  \([A-Z_][A-Z0-9_]*\): */\1: /p')

substitute() { sed "${SUBST_ARGS[@]}"; }

status=0

echo "==> kustomize build + kubeconform"
for path in "${FLUX_PATHS[@]}"; do
  echo "--- ${path}"
  if [[ -f "${path}/kustomization.yaml" ]]; then
    kustomize build "${path}" | substitute | kubeconform "${KUBECONFORM_FLAGS[@]}" - || status=1
  else
    # clusters/atlas has no kustomization.yaml: Flux applies every file
    kubeconform "${KUBECONFORM_FLAGS[@]}" "${path}" || status=1
  fi
done

echo "==> SOPS files are encrypted"
while IFS= read -r f; do
  if ! grep -q '^sops:' "$f"; then
    echo "NOT ENCRYPTED: $f  (run: task sops:encrypt)"
    status=1
  fi
done < <(find kubernetes clusters -name '*.sops.yaml')

exit "${status}"
