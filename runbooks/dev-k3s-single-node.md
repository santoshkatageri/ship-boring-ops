# Dev deployment runbook — k3s single node (2 vCPU, 8 GB RAM, 30 GB disk)

Deploys **dev only**. Nothing in this runbook touches `staging`, `prod` or `prod-dr`.

It deploys, in order:

1. `public-gists-parser` from this repo (`envs/dev`)
2. the KubeNivarak agent from `manifests/overlays/dev`

The demo app goes first because the agent needs a workload to watch.

## Cluster facts

| Item | Value |
|:--|:--|
| Provider | KubeKloud, server `kn-dev` |
| Public IP | `35.212.3.220` (changes when the server stops and starts) |
| SSH user | `kk_user` |
| Distribution | k3s, single node |
| Node size | 2 vCPU, 8 GB RAM, 30 GB disk |
| Ingress controller | Traefik (k3s default) — **not** nginx |
| Storage class | `local-path` (k3s default) |
| Firewall | 80 and 443 open to everyone; all ports open to the owner's IP only |

Because only 80/443 are open to the internet, `kubectl` and `ssh` only work from the owner's
whitelisted IP. If the IP changes, update the firewall rule in the KubeKloud panel.

## Step 0 — Connect from your Mac

### 0a. SSH into the server

The password is in the KubeKloud panel under **Credentials** (click the eye icon).

```bash
ssh kk_user@35.212.3.220
```

### 0b. Copy the kubeconfig to your Mac

k3s writes the admin kubeconfig to `/etc/rancher/k3s/k3s.yaml`, owned by root and pointing at
`127.0.0.1`. Copy it out, make it readable, and point it at the public IP:

```bash
ssh kk_user@35.212.3.220 '
  sudo cp /etc/rancher/k3s/k3s.yaml ~/k3s.yaml &&
  sudo chown kk_user: ~/k3s.yaml &&
  chmod 600 ~/k3s.yaml &&
  sed -i "s#https://127.0.0.1:6443#https://35.212.3.220:6443#" ~/k3s.yaml &&
  echo "kubeconfig ready"'
```

```bash
mkdir -p ~/.kube
scp kk_user@35.212.3.220:~/k3s.yaml ~/.kube/kn-dev.yaml
chmod 600 ~/.kube/kn-dev.yaml
```

### 0c. Name the context `kn-dev` and merge it

The k3s kubeconfig calls its context `default`. Rename it so a wrong-context apply is obvious:

```bash
kubectl --kubeconfig ~/.kube/kn-dev.yaml config rename-context default kn-dev
```

Merge it into your main kubeconfig so `--context kn-dev` works everywhere:

```bash
KUBECONFIG=~/.kube/config:~/.kube/kn-dev.yaml kubectl config view --flatten > /tmp/kube-merged
mv /tmp/kube-merged ~/.kube/config
chmod 600 ~/.kube/config
```

### 0d. Verify

```bash
kubectl config get-contexts
kubectl --context kn-dev get nodes -o wide
kubectl --context kn-dev get ingressclass
```

Expected: one node, `Ready`, and `traefik` listed as the ingress class.

If `kubectl` reports `x509: certificate is valid for ...`, the API server certificate does not
include the public IP. Fix it on the server by adding the SAN to `/etc/rancher/k3s/config.yaml`:

```yaml
tls-san:
  - 35.212.3.220
```

then `sudo systemctl restart k3s` and repeat 0b.

## Resource budget on this node

Requests are what the scheduler reserves; limits are the ceiling.

| Workload | CPU req / limit | Mem req / limit |
|:--|:--|:--|
| kubenivarak-gateway | 100m / 500m | 256Mi / 512Mi |
| kubernetes-mcp-server | 100m / 500m | 128Mi / 512Mi |
| opencost | 100m / 500m | 256Mi / 1Gi |
| kubenivarak-watcher (CronJob) | 100m / 500m | 256Mi / 512Mi |
| public-gists-parser | 500m / 1 | 512Mi / 1Gi |
| **Total** | **~0.9 / 3** | **~1.4Gi / 3.5Gi** |

Add roughly 0.2 CPU and 1–1.5 GB for k3s itself (server, CoreDNS, Traefik, metrics-server), plus
Prometheus and Postgres if you run them in-cluster. That lands near 1.6 of 2 vCPU and 4–6.5 of
8 GB — it fits, with about 0.4 vCPU of scheduling headroom. Do not add more workloads to dev.

The agent calls OpenAI over the network, so it does no heavy local compute.

## Prerequisites

- Both images exist in GHCR and are public:
  - `ghcr.io/santoshkatageri/public-gists-parser:0.1.0-dev`
  - `ghcr.io/santoshkatageri/kubenivarak:0.1.0-dev`
- A Postgres database with `pgvector` and `pgmq` reachable from the cluster. The dev overlay sets
  `KUBENIVARAK_STORE=postgres` but does not deploy a database. For dev, run one in-cluster on the
  `local-path` storage class or point `KN_DATABASE_URL` at an external instance.
- Prometheus reachable at `prometheus-server.prometheus.svc.cluster.local`. OpenCost reads cost data
  from it; without Prometheus the FinOps side returns nothing.
- The five secret values, exported in your shell (never committed):

```bash
export KN_DATABASE_URL='postgresql://user:password@host:5432/kubenivarak'
export KN_SLACK_BOT_TOKEN='xoxb-...'
export KN_SLACK_SIGNING_SECRET='...'
export KN_GITHUB_TOKEN='ghp_...'
export KN_OPENAI_API_KEY='sk-...'
```

## Single copy-paste run

Paste the whole block into one terminal on your Mac.

```bash
set -euo pipefail

CTX="kn-dev"
SHIP_BORING_OPS_DIR="$HOME/workspace/ship-boring-ops"
KUBENIVARAK_DIR="$HOME/workspace/kubenivarak"

: "${KN_DATABASE_URL:?export KN_DATABASE_URL first}"
: "${KN_SLACK_BOT_TOKEN:?export KN_SLACK_BOT_TOKEN first}"
: "${KN_SLACK_SIGNING_SECRET:?export KN_SLACK_SIGNING_SECRET first}"
: "${KN_GITHUB_TOKEN:?export KN_GITHUB_TOKEN first}"
: "${KN_OPENAI_API_KEY:?export KN_OPENAI_API_KEY first}"

echo "[1/9] Verify cluster and context"
kubectl config use-context "$CTX" >/dev/null
kubectl get nodes -o wide
[ "$(kubectl get nodes --no-headers | wc -l | tr -d ' ')" = "1" ] || { echo "expected 1 node"; exit 1; }

echo "[2/9] Detect ingress class"
if kubectl get ingressclass traefik >/dev/null 2>&1; then
  INGRESS_CLASS="traefik"
elif kubectl get ingressclass nginx >/dev/null 2>&1; then
  INGRESS_CLASS="nginx"
else
  echo "no traefik or nginx ingress class found"; exit 1
fi
echo "ingress class: $INGRESS_CLASS"

echo "[3/9] Deploy public-gists-parser (dev)"
cd "$SHIP_BORING_OPS_DIR"
if [ "$INGRESS_CLASS" = "traefik" ]; then
  kubectl kustomize envs/dev | sed 's/ingressClassName: nginx/ingressClassName: traefik/g' | kubectl --context "$CTX" apply -f -
else
  kubectl --context "$CTX" apply -k envs/dev
fi
kubectl --context "$CTX" -n public-gists-parser rollout status deploy/public-gists-parser --timeout=240s

echo "[4/9] App smoke test"
kubectl --context "$CTX" -n public-gists-parser port-forward svc/public-gists-parser 18080:80 >/tmp/pf-gists.log 2>&1 &
PF_PID=$!
trap 'kill $PF_PID >/dev/null 2>&1 || true' EXIT
sleep 3
curl -fsS http://127.0.0.1:18080/_health; echo
curl -fsS http://127.0.0.1:18080/octocat >/dev/null && echo "gists lookup OK"
kill $PF_PID >/dev/null 2>&1 || true
trap - EXIT

echo "[5/9] Ensure kubenivarak namespace"
kubectl --context "$CTX" create namespace kubenivarak --dry-run=client -o yaml | kubectl --context "$CTX" apply -f -

echo "[6/9] Upsert kubenivarak secret"
kubectl --context "$CTX" -n kubenivarak create secret generic kubenivarak-secrets \
  --from-literal=DATABASE_URL="$KN_DATABASE_URL" \
  --from-literal=SLACK_BOT_TOKEN="$KN_SLACK_BOT_TOKEN" \
  --from-literal=SLACK_SIGNING_SECRET="$KN_SLACK_SIGNING_SECRET" \
  --from-literal=GITHUB_TOKEN="$KN_GITHUB_TOKEN" \
  --from-literal=OPENAI_API_KEY="$KN_OPENAI_API_KEY" \
  --dry-run=client -o yaml | kubectl --context "$CTX" apply -f -

echo "[7/9] Deploy kubenivarak agent (dev)"
cd "$KUBENIVARAK_DIR"
if [ "$INGRESS_CLASS" = "traefik" ]; then
  kubectl kustomize manifests/overlays/dev | sed 's/ingressClassName: nginx/ingressClassName: traefik/g' | kubectl --context "$CTX" apply -f -
else
  kubectl --context "$CTX" apply -k manifests/overlays/dev
fi

echo "[8/9] Wait for gateway"
kubectl --context "$CTX" -n kubenivarak rollout status deploy/kubenivarak-gateway --timeout=240s
kubectl --context "$CTX" -n kubenivarak get pods,cronjobs,ingress

echo "[9/9] Run the watcher once"
kubectl --context "$CTX" -n kubenivarak delete job kn-manual-1 --ignore-not-found
kubectl --context "$CTX" -n kubenivarak create job --from=cronjob/kubenivarak-watcher kn-manual-1
kubectl --context "$CTX" -n kubenivarak wait --for=condition=complete job/kn-manual-1 --timeout=300s
kubectl --context "$CTX" -n kubenivarak logs job/kn-manual-1 --tail=200

echo "DONE: dev deployed and the watcher ran once."
```

## Success criteria

- `public-gists-parser` is `Ready` in namespace `public-gists-parser`, and both `/_health` and a
  real username lookup answer.
- `kubenivarak-gateway` is `Ready` in namespace `kubenivarak`.
- `kn-manual-1` completes, and its logs show a detected incident and a queued proposal.
- A proposal appears in the dev Slack channel, and approving it opens a PR that touches only
  `envs/dev/`.
- Nothing restarted in the last 30 minutes: `kubectl --context kn-dev get pods -A | grep -v Running`.

Only after all of those, move to the next environment.

## Troubleshooting

| Symptom | Cause | Fix |
|:--|:--|:--|
| `ImagePullBackOff` | package is private | make the GHCR package public, or add an image pull secret |
| `404` from the ingress host | ingress class mismatch | confirm `kubectl get ingress -A` shows `traefik` in the CLASS column |
| `kubectl` times out | your IP changed | update the firewall rule in the KubeKloud panel |
| OpenCost returns no cost | Prometheus missing | deploy Prometheus or point `PROMETHEUS_SERVER_ENDPOINT` at one |
| gateway `CrashLoopBackOff` | database unreachable | check `DATABASE_URL` and that Postgres has `pgvector` + `pgmq` |
| pods `Pending` | CPU requests exceed the node | lower the gists parser request, or drop a workload |

## Cleanup

```bash
kubectl --context kn-dev delete -k envs/dev
kubectl --context kn-dev delete -k manifests/overlays/dev
kubectl --context kn-dev delete namespace kubenivarak
```
