# Networking

![Traffic path](diagrams/traffic.png)

## Cilium

Talos is configured with `cni: none` and kube-proxy disabled; Cilium provides
both, using eBPF ([values](../kubernetes/infrastructure/controllers/cilium/values.yaml)).

- **kube-proxy replacement**: Cilium talks to the API through KubePrism
  (`localhost:7445`), Talos' node-local API load balancer, so it doesn't depend
  on the Service network it implements.
- **L2 announcements** replace MetalLB: `LoadBalancer` Services get an IP from
  `CiliumLoadBalancerIPPool` (`LB_POOL_START`-`LB_POOL_STOP`) and a worker
  answers ARP for it ([configs/cilium](../kubernetes/infrastructure/configs/cilium)).
- **Hubble** shows live network flows: `https://hubble.<domain>`.
- `devices: [eth0]` keeps the Tailscale interface out of the datapath, and
  [`common/06-pin-node-ip.yaml`](../talos/patches/common/06-pin-node-ip.yaml)
  makes kubelet and etcd use LAN IPs, not `100.x` tailnet ones.

## Gateway API (ingress)

Cilium implements the Gateway API with its embedded Envoy; there is no separate
ingress controller.

- One shared [`Gateway`](../kubernetes/infrastructure/configs/gateway/gateway.yaml)
  in namespace `gateway`, on the fixed IP `GATEWAY_IP`.
- An HTTPS listener for `*.<domain>` with a wildcard certificate that
  cert-manager issues from the annotation on the Gateway.
- The HTTP listener only redirects to HTTPS.
- Apps attach from their own namespace:

  ```yaml
  apiVersion: gateway.networking.k8s.io/v1
  kind: HTTPRoute
  spec:
    parentRefs:
      - {name: atlas-gateway, namespace: gateway, sectionName: https}
    hostnames: [myapp.${CLUSTER_DOMAIN}]
    rules:
      - backendRefs: [{name: myapp, port: 80}]
  ```

## TLS

cert-manager uses **DNS-01 with Cloudflare**, so certificates work for services
that are never exposed to the internet. Use `letsencrypt-staging` while
experimenting, since production has strict rate limits.

## Remote access (Tailscale)

Two independent paths:

| | What | Configured in |
|---|---|---|
| Node level | `siderolabs/tailscale` system extension, each node joins the tailnet. `talosctl` keeps working even if Kubernetes is down. | `talos/schematic.yaml`, `talos/patches/common/05-tailscale.yaml`, `tailscale_authkey` tfvar |
| Cluster level | Tailscale operator + `Connector`: subnet router for `NODE_NETWORK`, so the Gateway IP and API VIP are reachable from any tailnet device. | `controllers/tailscale-operator`, `configs/tailscale` |

The operator authenticates with an OAuth client (admin console: Settings >
OAuth clients, write access to *Devices Core* and *Auth Keys*, tag
`tag:k8s-operator`). The tailnet policy must let `tag:k8s-operator` own
`tag:k8s`:

```json
"tagOwners": {
  "tag:k8s-operator": [],
  "tag:k8s": ["tag:k8s-operator"]
}
```
