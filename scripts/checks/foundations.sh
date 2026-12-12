#!/usr/bin/env bash
# Validation and mocked plans only. This script never applies infrastructure.
set -euo pipefail
cd "$(dirname "$0")/../.."
terraform fmt -check -recursive terraform
for cloud in aws gcp; do
  directory="terraform/environments/$cloud-foundations"
  terraform -chdir="$directory" init -backend=false -input=false -lockfile=readonly
  terraform -chdir="$directory" validate
  terraform -chdir="$directory" test -no-color
done
tflint --chdir=terraform/environments/aws-foundations \
  --var=account_id=123456789012 --var=budget_alert_email=ops@example.invalid
tflint --chdir=terraform/environments/gcp-foundations \
  --var=project_id=phase1-example --var=billing_account_id=AAAAAA-BBBBBB-CCCCCC \
  --var=budget_alert_email=ops@example.invalid
(
  cd ansible
  ansible-lint --offline playbooks
)
python3 -m unittest discover -s scripts/checks -p 'test_*.py' -v
for environment in dev staging prod prod-dr local-dev; do
  kustomize build "envs/$environment" | kubeconform -strict -summary
done
gitleaks dir --redact --no-banner .
