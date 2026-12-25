# AtGlance on Kubernetes

Deploy the AtGlance Community Edition management console (4.0.0 and later) on a Kubernetes cluster, with
plain manifests (Kustomize) or with the Helm chart. Both create the same objects.

| Folder | What it is |
|---|---|
| [`manifests/`](manifests/) | Kustomize: `base/` (console, database, gateway, controller) and `components/` (optional features) |
| [`helm/atglance/`](helm/atglance/) | Helm chart, settings in [`values.yaml`](helm/atglance/values.yaml) |
| [`atglance-kubernetes.excalidraw`](atglance-kubernetes.excalidraw) | Diagram of the deploy steps and the running objects: open it at [excalidraw.com](https://excalidraw.com) (Open, or drag the file in) |

## Requirements

- Kubernetes 1.27 or later, `kubectl` 1.27 or later. For the chart, Helm 3.14 or later.
- linux/amd64 nodes: the images are published for amd64 only.
- A default storage class (or set one, see [Storage](#storage)). About 25 GB of volumes with every feature on.
- About 2 CPU and 3 GB of memory for the console, 4 CPU and 6 GB with every feature on.
- Outbound HTTPS from the cluster to Docker Hub (images) and atglance.live (licence activation).
- metrics-server (the metrics API), for the autoscalers and for CPU and memory on the Ops Tools page. Most managed
  clusters have it; check with `kubectl top nodes`. See [Autoscaling](#autoscaling).
- Optional: an Ingress controller for a host name and TLS.

## What gets deployed

Everything goes in one namespace (`atglance` by default). The workloads have fixed names, because the console,
the gateway and the controller find each other by them: install one AtGlance per namespace.

| Workload | Image | Purpose |
|---|---|---|
| `app` | `atglance/ce-atglance-app` | Web console and API. Its built-in proxy (container port 8080) is the front door. Autoscaled, 1 to 5 pods. |
| `worker`, `scheduler` | `atglance/ce-atglance-app` | Background jobs and scheduled tasks. Run exactly one scheduler. |
| `db` | `mysql:8.0` | Console database (port 23306, inside the cluster only). |
| `redis` | `redis:7-alpine` | Cache and queue (port 26379, inside the cluster only). |
| `gateway` | `atglance/ce-atglance-gateway` | API gateway (Kong, port 8002): the `atglance` CLI and AI clients (`/mcp`). Autoscaled, 1 to 3 pods. |
| `mcp` | `atglance/ce-atglance-mcp` | Read-only MCP server. Off until switched on in Settings > Plugins. Autoscaled, 1 to 3 pods, while on. |
| `controller` | `atglance/ce-atglance-app` | Starts and stops the optional services by scaling them (Plugins, AI Connect, Ops Tools), reads pod logs for the Ops Tools log viewer. Its Role may scale only the optional workloads. |

Optional features:

| Feature | Kustomize component | Helm value | Workloads |
|---|---|---|---|
| Ops Tools (super administrator) | `components/ops-tools` | `opsTools.enabled` (on) | `ops-phpmyadmin`, `ops-kong-manager`, `ops-logs`, `ops-tsdb` |
| Agent Monitoring (premium) | `components/agent-monitoring` | `agentMonitoring.enabled` | `tsdb`, `agent-monitoring` (autoscaled, 1 to 5 pods, while on), `agent-gateway`, `agent-worker` |
| Remote Tunnel (premium) | `components/remote-tunnel` | `remoteTunnel.enabled` | `remote-tunnel`, `tunnel` |
| Cloud Connect (premium) | `components/cloud-connect` | `cloudConnect.enabled` | `cloud-connect` |
| Claude Code for AI Connect | `components/claude-code` | `claudeCode.enabled` | `claude-code` |

Premium features also need a licence with that feature (Admin Settings > Licence), then the switch in
Settings > Plugins.

Entry points:

| Service | Port | Used by |
|---|---|---|
| `console` | 8000 | Browsers, and agents (`ws(s)://<console>/agent/v1/connect`) |
| `gateway` | 8002 | The `atglance` CLI (`http(s)://<gateway>:8002`) and AI clients (`/mcp`) |
| `tunnel-connectors` | 8443 | Agent Tunnel connectors (Remote Tunnel only) |

Both are `LoadBalancer` services by default. On a cluster without load balancers use `NodePort`, or an Ingress
(see [Ingress and TLS](#ingress-and-tls)).

---

## Option A: Kustomize

### 1. Get the files

```bash
git clone https://github.com/AtGlance-system/atGlance.git
cd atGlance/kubernetes
```

### 2. Choose the features

Edit [`manifests/kustomization.yaml`](manifests/kustomization.yaml): uncomment the components you want under
`components:`. The image tag is set under `images:` (`4.0.0`).

### 3. Create the namespace and the passwords

The passwords have no defaults. Create them once; MySQL and TimescaleDB keep the first values in their volumes.

```bash
kubectl create namespace atglance

kubectl -n atglance create secret generic atglance-secrets \
  --from-literal=DB_PASSWORD="$(openssl rand -hex 24)" \
  --from-literal=REDIS_PASSWORD="$(openssl rand -hex 24)" \
  --from-literal=TSDB_PASSWORD="$(openssl rand -hex 24)" \
  --from-literal=ATGLANCE_AGENT_GATEWAY_SECRET="$(openssl rand -hex 32)"

kubectl -n atglance create secret generic atglance-db-root \
  --from-literal=DB_ROOT_PASSWORD="$(openssl rand -hex 24)"
```

PowerShell (no `openssl`): replace each `$(openssl rand -hex 24)` with
`$(-join ((1..48) | % { '{0:x}' -f (Get-Random -Max 16) }))`.

Optional, for Claude Code: `kubectl -n atglance create secret generic atglance-claude-code --from-literal=ANTHROPIC_API_KEY=sk-ant-...`
(or enter the key later in Settings > AI Connect).

### 4. Deploy

```bash
kubectl apply -k manifests
kubectl -n atglance rollout status deploy/app --timeout=10m
kubectl -n atglance get pods
kubectl -n atglance get svc console gateway
```

The first start runs the database migrations (1 to 2 minutes). Continue with [After the install](#after-the-install).

### Change the settings

- Another namespace: change `namespace:` in `manifests/kustomization.yaml` and use it in the commands above.
- Agent Monitoring: the address agents connect to, when it differs from the console's own, is
  `ATGLANCE_AGENT_PUBLIC_URL` in `components/agent-monitoring/config.yaml`.
- Remote Tunnel: `ATGLANCE_TUNNEL_PUBLIC_URL` (`wss://<tunnel-connectors address>:8443`) and `TUNNEL_PUBLIC_NAMES`
  (the host names in the tunnel certificate) in `components/remote-tunnel/config.yaml`.
- Storage size or class: edit the `PersistentVolumeClaim` objects (`base/app.yaml`, `base/data.yaml`, the components),
  or add a patch in `kustomization.yaml`.

Apply again with `kubectl apply -k manifests`. This keeps the replicas the autoscalers set for `app`,
`gateway` and `agent-monitoring`, but sets the other optional workloads back to the replicas in the files (Ops Tools, MCP and
Claude Code to 0): switch them on again in the console if you use them. After changing a
ConfigMap, restart the console pods: `kubectl -n atglance rollout restart deploy`.

---

## Option B: Helm

### 1. Get the chart

```bash
git clone https://github.com/AtGlance-system/atGlance.git
cd atGlance/kubernetes
```

### 2. Install

```bash
helm upgrade --install atglance helm/atglance \
  --namespace atglance --create-namespace \
  --wait --timeout 15m
```

The chart creates random passwords (Secrets `atglance-secrets` and `atglance-db-root`) on the first install and
keeps them on upgrades and after `helm uninstall`.

Premium features (Agent Monitoring, Remote Tunnel, Cloud Connect) work only with a licence that includes them.
Turn on the ones your licence covers in your own values file, then switch them on in Settings > Plugins:

```yaml
# my-values.yaml, then: helm upgrade --install atglance helm/atglance -n atglance --create-namespace -f my-values.yaml
agentMonitoring: {enabled: true}
remoteTunnel:
  enabled: true
  publicUrl: wss://tunnel.example.com:8443
  publicNames: tunnel.example.com
persistence:
  storageClass: managed-csi
  appStorage: {size: 20Gi, accessMode: ReadWriteMany}
service:
  console: {type: ClusterIP}
ingress:
  enabled: true
  className: nginx
  console: {host: console.example.com}
  gateway: {host: api.console.example.com}
  tls:
    - {secretName: console-tls, hosts: [console.example.com, api.console.example.com]}
```

Every setting is described in [`values.yaml`](helm/atglance/values.yaml). Your own passwords instead of random
ones: `secrets.existingSecret` and `secrets.existingRootSecret` (create them as in Option A, step 3).

### Upgrade, check, remove

```bash
helm upgrade atglance helm/atglance -n atglance --reset-then-reuse-values --wait --timeout 15m
helm -n atglance status atglance
helm -n atglance uninstall atglance     # keeps the volumes (data) and the password Secrets
```

`--reset-then-reuse-values` keeps your settings and takes the defaults of settings new in this chart version
(`--reuse-values` does not, and fails on a newer chart). With your own values file, use `-f my-values.yaml` instead.
The chart keeps the replicas the console and the autoscalers set, so an upgrade does not switch features off or
scale the console down.
`helm rollback` restores the replicas stored with the older revision, which can switch MCP, Ops Tools or Claude
Code off: switch them on again in the console after a rollback.

---

## After the install

1. Find the console's address: `kubectl -n atglance get svc console` (`EXTERNAL-IP`, port 8000). Without a load
   balancer: `kubectl -n atglance port-forward svc/console 8000:8000`, then open http://localhost:8000.
2. Open it and run the setup wizard (organization, first administrator).
3. Add a licence in Admin Settings > Licence (key from atglance.live, or a licence file). Without one the console is
   read-only.
4. Switch on the features you deployed in Settings > Plugins.
5. Point the `atglance` CLI at the gateway: `atglance login --server http://<gateway address>:8002`.

> [!IMPORTANT]
> Always open the console through the `console` service (or your Ingress). Do not port-forward the `app` pod's port
> 8000: that is the PHP server behind the console's proxy, and Ops Tools (`/_ops/...`), Agent Monitoring, Remote
> Tunnel and Cloud Connect pages answer 404 or fail there.

## Network policies

The chart (`networkPolicies.enabled`, on by default) and the manifests restrict who may connect to what:

| Pod | Accepts connections from | May connect to |
|---|---|---|
| `db` (23306) | app, worker, scheduler, controller, agent-monitoring, agent-worker, remote-tunnel, cloud-connect, ops-phpmyadmin | nothing |
| `redis` (26379) | the same, plus agent-gateway, without ops-phpmyadmin | nothing |
| `tsdb` (5432) | app, worker, scheduler, controller, agent-monitoring, agent-worker, ops-tsdb | nothing |
| `mcp` (8010) | gateway | app (8000) and DNS |
| `controller` (2375) | the console's own pods | (not restricted) |

They take effect only with a network plugin that enforces NetworkPolicy (Calico, Cilium, Antrea, ...). Docker
Desktop's built-in Kubernetes does not. Turn them off with `--set networkPolicies.enabled=false`, or drop
`network-policies.yaml` from the kustomization.

## Autoscaling

Four Deployments have a HorizontalPodAutoscaler (`autoscaling/v2`) that scales on CPU use, in percent of the pod's
CPU request (70 % by default):

| Autoscaler | Pods | Kustomize file | Helm value |
|---|---|---|---|
| `app` (web console and API) | 1 to 5 | `base/hpa.yaml` | `autoscaling.app` |
| `gateway` (Kong API gateway) | 1 to 3 | `base/hpa.yaml` | `autoscaling.gateway` |
| `mcp` (MCP server) | 1 to 3 | `base/hpa.yaml` | `autoscaling.mcp` |
| `agent-monitoring` (Servers pages, agents API) | 1 to 5 | `components/agent-monitoring/hpa.yaml` | `autoscaling.agentMonitoring` |

- They need the metrics API. Without metrics-server they show `cpu: <unknown>` and keep the current pods. To install
  it: `kubectl apply -f https://github.com/kubernetes-sigs/metrics-server/releases/latest/download/components.yaml`
  (on Docker Desktop, kind and minikube also add `--kubelet-insecure-tls` to its container arguments).
- MCP and Agent Monitoring are switched on and off in the console, which scales them to 1 or 0 pods. At 0 pods the
  autoscaler pauses (`ScalingActive False ... replica count of the target is zero`); when switched on it scales again.
- Scaling down waits 5 minutes after the load drops.
- The gateway is DB-less (its routes are in the image), so every gateway pod is the same. Its rate limits are counted
  per pod: with 3 pods a client can make up to 3 times the limit.
- The console's own rate limits (console 4.0.0+) count each CLI host separately. The `app` pods find the gateway pods
  through the headless service `gateway-pods` (`ATGLANCE_GATEWAY_HOST`, looked up at most once a minute) and take the
  host's address from their requests. A new gateway pod is known within a minute; until then its requests share one counter.
- Every `app` and `agent-monitoring` pod mounts the `app-storage` volume. With more than one node, use a
  ReadWriteMany storage class (see [Storage](#storage)), or the extra pods stay `ContainerCreating` with a
  `Multi-Attach` error. Web sessions are stored in the database and the cache in Redis, so any pod serves any request.
- Updates of `app`, `gateway` and `agent-monitoring` are rolling (one extra pod, none taken away first), so the console stays up.

```bash
kubectl -n atglance get hpa
```

Helm settings, per autoscaler: `enabled`, `minReplicas`, `maxReplicas`, `targetCPUUtilization`,
`targetMemoryUtilization` (empty, or a percent to scale on memory too) and `scaleDownStabilizationSeconds`. Example:
`--set autoscaling.app.maxReplicas=10`. Kustomize: edit the `hpa.yaml` files. To turn an autoscaler off in
Kustomize, remove its object and set `replicas` in the Deployment.

## Ingress and TLS

With an Ingress, TLS ends at the Ingress controller. It must send `X-Forwarded-Proto`, and pass WebSocket
upgrades (agents, the Remote Tunnel browser terminal); ingress-nginx does both. Route the console host to the
`console` service, port 8000, and the gateway (its own host, or keep its `LoadBalancer`) to the `gateway` service,
port 8002. Helm: `ingress.enabled=true` (example above). Kustomize: add your own `Ingress` to
`manifests/kustomization.yaml` and set both services to `ClusterIP`.

Agent Tunnel connectors use mutual TLS on port 8443: expose `tunnel-connectors` directly (load balancer or
`NodePort`), not through an HTTP Ingress.

## Storage

| Volume | Default | Holds |
|---|---|---|
| `app-storage` | 10 Gi, ReadWriteOnce | `.env` with `APP_KEY` (encrypts stored secrets), uploaded files, logs. Shared by app, worker, scheduler, controller and the plugin services |
| `db-data` | 10 Gi | MySQL |
| `redis-data` | 1 Gi | Redis |
| `tsdb-data` | 10 Gi | Agent Monitoring time series |
| `tunnel-secret` | 16 Mi | Secret shared by the Remote Tunnel service and the tunnel gateway |

`app-storage` is mounted by several pods. ReadWriteOnce works only while they all run on one node. On a cluster
with more nodes, use a ReadWriteMany storage class (NFS, Azure Files, Amazon EFS, ...): Helm
`persistence.storageClass` and `persistence.appStorage.accessMode=ReadWriteMany`; Kustomize: edit `base/app.yaml`.

## Backup

```bash
# Console database
kubectl -n atglance exec db-0 -- sh -c 'MYSQL_PWD="$MYSQL_ROOT_PASSWORD" mysqldump -h127.0.0.1 -P23306 -uroot --single-transaction --routines --no-tablespaces atglance' > atglance-db.sql
# .env (APP_KEY) and uploaded files
kubectl -n atglance exec deploy/app -- tar czf - -C /app/storage . > atglance-storage.tgz
# Agent Monitoring time series
kubectl -n atglance exec tsdb-0 -- pg_dump -Fc -U atglance atglance_metrics > atglance-metrics.dump
```

Keep `atglance-storage.tgz` safe: without its `APP_KEY` the stored passwords and keys cannot be read.

## Troubleshooting

| What you see | Check |
|---|---|
| A pod stays `Pending` | `kubectl -n atglance describe pod <pod>`: usually no storage class or no free node. |
| `app` is not ready after 10 minutes | `kubectl -n atglance logs deploy/app`: database password or migrations. |
| `agent-worker` restarts a few times right after the install | It starts before the app pod's database migrations and TimescaleDB are ready, and restarts until they are; it settles within a few minutes. |
| A pod stays in `Init` with `waiting for APP_KEY from the app pod` | The app pod has not written `.env` yet (first start): check `kubectl -n atglance logs deploy/app`. The plugin pods, worker and scheduler wait for it so they all use the same key. |
| Kong (`gateway`) restarts with `worker process ... exited on signal 9` | Raise its memory limit, or keep `KONG_NGINX_WORKER_PROCESSES` low (2). |
| Ops Tools or a plugin switch says "The service controller is not reachable" | `kubectl -n atglance logs deploy/controller`; the controller pod must run and reach the Kubernetes API. |
| `/_ops/...` or plugin pages answer 404 | The browser is not going through the `console` service (see After the install). |
| `/mcp` answers 502 | MCP is off: switch it on in Settings > Plugins > MCP Server. |
| `kubectl get hpa` shows `cpu: <unknown>` | No metrics API: install metrics-server (see [Autoscaling](#autoscaling)). At 0 pods (feature off) this is normal. |
| New `app` pods stay `ContainerCreating`, event `Multi-Attach error` | `app-storage` is ReadWriteOnce and the pod landed on another node: use a ReadWriteMany class. |
| `helm upgrade` fails with `nil pointer evaluating interface {}.app` | Upgrade with `--reset-then-reuse-values`, not `--reuse-values`. |

## Not available on Kubernetes

- NFS Storage: the console cannot mount NFS shares into its pods here. Use S3, Azure or Google Drive targets.
- The parked Remote Tunnel features (site-to-site IPsec, point-to-site VPN).
