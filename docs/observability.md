# Observability

Everything lives in the `monitoring` namespace ([manifests](../kubernetes/observability)).

| Component | Role |
|---|---|
| kube-prometheus-stack | Prometheus Operator, Prometheus (7 days), Alertmanager, Grafana, node-exporter, kube-state-metrics |
| Loki (single binary) | log storage, 7-day retention, filesystem on Longhorn |
| Alloy (DaemonSet) | tails pod logs through the Kubernetes API and pushes them to Loki |

Grafana: `https://grafana.<domain>`. User `admin`; get the generated password with:

```bash
kubectl -n monitoring get secret kube-prometheus-stack-grafana -o jsonpath='{.data.admin-password}' | base64 -d
```

## Talos specifics

Talos binds the controller-manager, scheduler and etcd metrics to localhost,
and etcd isn't a pod. So:

- [`talos/patches/controlplane/02-etcd-and-metrics.yaml`](../talos/patches/controlplane/02-etcd-and-metrics.yaml)
  binds them on all interfaces;
- the chart scrapes etcd by IP (`CONTROLPLANE_IP:2381`) and kube-proxy
  monitoring is off (Cilium replaces it).

## Adding metrics and dashboards

- Prometheus picks up **any** `ServiceMonitor`/`PodMonitor`/`PrometheusRule`
  in any namespace; no `release:` label is needed. Example:
  [the CNPG PodMonitor](../kubernetes/databases/cluster.yaml).
- Grafana loads any ConfigMap labelled `grafana_dashboard: "1"` (folder from the
  `grafana_folder` annotation). Add the annotation
  `kustomize.toolkit.fluxcd.io/substitute: disabled`, or Flux will try to
  substitute the dashboard's `${variables}`. Example: the CloudNativePG
  dashboard generated in [`kubernetes/databases/kustomization.yaml`](../kubernetes/databases/kustomization.yaml).
