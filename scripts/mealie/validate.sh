#!/usr/bin/env bash
# Render/schema/contracts only; no cluster credentials or AWS calls.
set -euo pipefail
cd "$(dirname "$0")/../.."
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
for environment in local-dev preprod; do
  manifest="$scratch/$environment.yaml"
  kustomize build "envs/$environment/mealie" > "$manifest"
  kubeconform -strict -summary -kubernetes-version 1.36.0 "$manifest"
  python3 scripts/mealie/check-manifests.py "$manifest" --environment "$environment"
done
python3 - <<'PY'
from pathlib import Path
import yaml
for env in ("local-dev", "preprod"):
    app = yaml.safe_load(Path(f"argocd-apps/mealie/{env}.yaml").read_text())
    assert app["kind"] == "Application" and app["apiVersion"] == "argoproj.io/v1alpha1"
    assert app["spec"]["source"]["path"] == f"envs/{env}/mealie"
    assert app["spec"]["source"]["targetRevision"] == "main"
    assert app["spec"]["destination"]["namespace"] == f"mealie-{env}"
    assert "automated" not in app["spec"]["syncPolicy"]
    assert not app["metadata"].get("finalizers")
    if env == "preprod":
        assert app["spec"]["destination"].get("name") == "havcon-preprod"
        assert "server" not in app["spec"]["destination"]
    print(f"PASS: {env} Argo CD opt-in/destination contract")
PY
gitleaks dir --redact --no-banner .
