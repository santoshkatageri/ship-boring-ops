#!/usr/bin/env bash
# Offline validation only. No kubectl, AWS or gcloud calls and no Terraform apply.
set -euo pipefail
cd "$(dirname "$0")/../.."
python3 -m unittest discover -s scripts/phase0 -p 'test_*.py' -v
sh -n platform/spikes/metadata/base/probe-metadata.sh
bash -n scripts/phase0/aws-runtime.sh
bash -n terraform/modules/aws-k3s/templates/bootstrap.sh
terraform fmt -check -recursive terraform
tf_check_dir=$(mktemp -d)
trap 'rm -rf "$tf_check_dir"' EXIT
# Existing locks only contain macOS hashes. Add authenticated platform hashes in
# a temporary copy; never rewrite the repository's local-dev/cloud lockfiles.
python3 - "$tf_check_dir" <<'PY'
from pathlib import Path
import shutil
import sys
shutil.copytree("terraform", Path(sys.argv[1]) / "terraform",
                ignore=shutil.ignore_patterns(".terraform", "*.tfstate", "*.tfstate.*", "*.tfvars"))
# TFLint evaluates the legacy AWS root's file() expression. A non-credential
# fixture prevents any dependency on the caller's real ~/.ssh public-key file.
(Path(sys.argv[1]) / "validation.pub").write_text("offline-validation-only\n")
PY
tf_platform=$(terraform version -json | python3 -c 'import json,sys; print(json.load(sys.stdin)["platform"])')
for environment in aws-dev local-dev aws-spike; do
  tf_root="$tf_check_dir/terraform/environments/$environment"
  terraform -chdir="$tf_root" get
  terraform -chdir="$tf_root" providers lock -platform="$tf_platform"
  # Backend disabled; init downloads providers but never creates infrastructure.
  terraform -chdir="$tf_root" init -backend=false -input=false -lockfile=readonly
  terraform -chdir="$tf_root" validate
  if [ "$environment" = aws-spike ]; then
    terraform -chdir="$tf_root" test
  fi
  if [ "$environment" = aws-dev ]; then
    tflint --chdir="$tf_root" --var="ssh_public_key_path=$tf_check_dir/validation.pub"
  else
    tflint --chdir="$tf_root"
  fi
done
(
  cd ansible
  ansible-lint --offline playbooks/phase0-verify.yml
)
for directory in platform/spikes/scale platform/spikes/metadata/aws \
  platform/spikes/metadata/gcp platform/spikes/metadata/isolation; do
  kustomize build "$directory" | kubeconform -strict -summary
done
kubeconform -strict -summary terraform/modules/aws-k3s/templates/controllers.yaml
gitleaks dir --redact --no-banner .
