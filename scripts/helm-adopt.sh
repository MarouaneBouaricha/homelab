#!/usr/bin/env bash
# Let Helm (and so Flux) take over objects that were installed from plain
# manifests. Renders the chart as Flux would, then marks every rendered object
# that already exists in the cluster as owned by the release. Objects only the
# chart has are left alone (Helm creates them); objects only the cluster has are
# not touched (delete them by hand once the release is healthy).
#
# Needs: helm, kubectl, python3 with PyYAML.
# Usage: scripts/helm-adopt.sh <release> <namespace> <repo-url> <chart> <version> [--dry-run] [-- <extra helm template args>]
#   scripts/helm-adopt.sh longhorn longhorn-system https://charts.longhorn.io longhorn 1.12.1 --dry-run
set -euo pipefail

release=$1 namespace=$2 repo=$3 chart=$4 version=$5
shift 5
dry_run=false
if [[ "${1:-}" == "--dry-run" ]]; then dry_run=true; shift; fi
[[ "${1:-}" == "--" ]] && shift

# kind/name<TAB>namespace ("" for cluster-scoped) of every rendered object.
# Namespaced objects without metadata.namespace land in the release namespace.
list_objects() {
  python3 -c '
import subprocess, sys, yaml
ns = sys.argv[1]
scoped = {}
for line in subprocess.run(["kubectl", "api-resources", "--no-headers", "-o", "wide"],
                           capture_output=True, text=True, check=True).stdout.splitlines():
    cols = line.split()
    # NAME [SHORTNAMES] APIVERSION NAMESPACED KIND VERBS...
    idx = next(i for i, c in enumerate(cols) if c in ("true", "false"))
    scoped[cols[idx + 1]] = cols[idx] == "true"
for d in yaml.safe_load_all(sys.stdin):
    if not d:
        continue
    kind, name = d["kind"], d["metadata"]["name"]
    obj_ns = (d["metadata"].get("namespace") or ns) if scoped.get(kind, True) else ""
    print(kind + "/" + name + "\t" + obj_ns)
' "$namespace"
}

adopted=0
while IFS=$'\t' read -r obj ns; do
  nsflag=(); [[ -n "$ns" ]] && nsflag=(-n "$ns")
  kubectl get "${nsflag[@]}" "$obj" >/dev/null 2>&1 || continue
  adopted=$((adopted + 1))
  if $dry_run; then echo "  would adopt $obj ${ns:+(ns $ns)}"; continue; fi
  kubectl "${nsflag[@]}" label "$obj" app.kubernetes.io/managed-by=Helm --overwrite >/dev/null
  kubectl "${nsflag[@]}" annotate "$obj" \
    meta.helm.sh/release-name="$release" \
    meta.helm.sh/release-namespace="$namespace" --overwrite >/dev/null
  echo "  adopted $obj ${ns:+(ns $ns)}"
done < <(helm template "$release" "$chart" --repo "$repo" --version "$version" \
           --namespace "$namespace" --include-crds "$@" | list_objects | tr -d '\r')

echo "${release}: ${adopted} existing objects $($dry_run && echo 'would be' || echo 'were') adopted"
