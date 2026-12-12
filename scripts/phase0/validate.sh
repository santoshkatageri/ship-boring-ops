#!/usr/bin/env bash
# Offline validation only. No kubectl, AWS or gcloud calls and no Terraform apply.
set -euo pipefail
cd "$(dirname "$0")/../.."
python3 -m unittest discover -s scripts/phase0 -p 'test_*.py' -v
sh -n platform/spikes/metadata/base/probe-metadata.sh
terraform fmt -check -recursive terraform
for environment in aws-dev local-dev; do
  # Backend disabled; init downloads providers but never creates infrastructure.
  terraform -chdir="terraform/environments/$environment" init -backend=false -input=false -lockfile=readonly
  terraform -chdir="terraform/environments/$environment" validate
  tflint --chdir="terraform/environments/$environment"
done
(
  cd ansible
  ansible-lint --offline playbooks/phase0-verify.yml
)
for directory in platform/spikes/scale platform/spikes/metadata/aws \
  platform/spikes/metadata/gcp platform/spikes/metadata/isolation; do
  kustomize build "$directory" | kubeconform -strict -summary
done
gitleaks dir --redact --no-banner .
