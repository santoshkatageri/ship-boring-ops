#!/usr/bin/env bash
# Install Argo CD and Argo CD Image Updater, then hand the cluster to the root app.
# Usage: KUBECONFIG=~/.kube/havcon-dev.yaml scripts/bootstrap-argocd.sh [env]   (default: local-dev)
set -euo pipefail
ENV_NAME="${1:-local-dev}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"

kubectl create namespace argocd --dry-run=client -o yaml | kubectl apply -f -
kubectl apply -n argocd --server-side --force-conflicts -k "$ROOT/platform/argocd"
kubectl -n argocd rollout status deploy/argocd-server --timeout=300s
kubectl -n argocd rollout status deploy/argocd-repo-server --timeout=300s
kubectl -n argocd rollout status statefulset/argocd-application-controller --timeout=300s

kubectl apply -n argocd --server-side --force-conflicts -k "$ROOT/platform/image-updater"
kubectl -n argocd rollout status deploy/argocd-image-updater-controller --timeout=300s || true

if ! kubectl -n argocd get secret ship-boring-ops-writeback >/dev/null 2>&1; then
  echo "NOTE: secret argocd/ship-boring-ops-writeback is missing; Image Updater cannot write tags back." >&2
  echo "  kubectl -n argocd create secret generic ship-boring-ops-writeback --from-file=sshPrivateKey=<deploy-key> --from-literal=insecure=false" >&2
fi

kubectl apply -f "$ROOT/platform/bootstrap/root-$ENV_NAME.yaml"
