#!/usr/bin/env bash
# Chaos scenarios for the local kind cluster (namespace "chaos"). Usage: chaos.sh up|break|down
set -euo pipefail
cd "$(dirname "$0")/../platform/chaos"
case "${KUBECONFIG:-}" in *havcon-dev*) ;; *) echo "refusing: KUBECONFIG must be the havcon-dev kind cluster" >&2; exit 1;; esac

case "${1:-}" in
  up)    # healthy baselines, plus the workloads that are broken from the start
    kubectl apply -f namespace.yaml
    kubectl apply -f scenarios/cfg-crash-v1.yaml -f scenarios/image-bad-v1.yaml -f scenarios/cm-missing-v1.yaml
    kubectl -n chaos rollout status deploy/cfg-crash deploy/image-bad deploy/cm-missing --timeout=180s
    kubectl apply -f scenarios/oom-app.yaml -f scenarios/too-big.yaml -f scenarios/not-ready.yaml -f scenarios/monkey-victim.yaml ;;
  break) # bad releases rolled out on top of the healthy baselines
    kubectl apply -f scenarios/cfg-crash-v2.yaml -f scenarios/image-bad-v2.yaml -f scenarios/cm-missing-v2.yaml ;;
  down)  # leave the namespace in place, scaled to zero
    kubectl -n chaos scale deploy --all --replicas=0 ;;
  *) echo "usage: $0 up|break|down" >&2; exit 2 ;;
esac
