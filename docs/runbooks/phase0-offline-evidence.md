# Phase 0 offline validation evidence

Run on 2026-12-12 from `codex/phase0-k3s-spike`, branched from `main` at
`8528b2ba7608d3a9e4458ca90297de533128e25d`.

Command: `bash scripts/phase0/validate.sh`, with the pinned tools on PATH.
Exit status: **0**. This validates preparation only; it does not satisfy the
cloud spike exit criteria.

| Check | Observed result |
|:--|:--|
| Python probe regressions | 17 tests, all passed; covers HTTP 401/403, broken positive controls, unexpected curl failures, empty/wrong-cloud/wrong-region node snapshots, wrong GCP project, missing taints, duplicate provider IDs and the 3-node cap. |
| Shell syntax | `sh -n platform/spikes/metadata/base/probe-metadata.sh` passed. |
| Terraform format | `terraform fmt -check -recursive terraform` passed; existing files unchanged. |
| Terraform init | Temporary copies of both existing roots; `providers lock -platform=<runner-platform>` adds verified platform checksums before `init -backend=false -input=false -lockfile=readonly`. Repository lockfiles unchanged. No account authentication or backend access. |
| Terraform validate | `aws-dev` and `local-dev`: `Success! The configuration is valid.` |
| TFLint | Both environment roots: exit 0, default Terraform ruleset. The legacy AWS root receives a temporary text fixture for `ssh_public_key_path`; no real SSH key is needed. No cloud-specific rule plugin claimed. |
| Ansible lint | `ansible-lint --offline playbooks/phase0-verify.yml`: 0 failures, 0 warnings, 2 files; production profile. Existing Ansible roles were not modified or declared lint-clean. |
| Kustomize + strict kubeconform | Scale: 2 valid resources. AWS metadata: 3 valid. GCP metadata: 3 valid. Isolation: 1 valid. All: 0 invalid, 0 errors, 0 skipped. |
| Gitleaks | `gitleaks dir --redact --no-banner .`: no leaks found. |
| Plan | No Phase 0 Terraform resources added. No account-backed plan run; this is not a deployable cloud plan. |
| Protected paths | No changes to `.abacus.donotdelete`, `envs/`, existing Terraform, platform/local-dev, app-of-apps, local-dev runbooks or existing Ansible roles. |

Tools: Terraform 1.16.4; TFLint 0.60.0; Kustomize 5.7.1; kubeconform 0.7.0;
Gitleaks 8.24.3; Python 3.12; ansible-lint 25.12.0; ansible-core 2.19.4.
The new CI workflow uses Python 3.12 because the installed system Python 3.15
is incompatible with this ansible-lint release; no system Python was changed.
The first Linux run exposed macOS-only provider hashes in the existing locks;
validation now adds runner-platform hashes only in a temporary copy.
The next run exposed the legacy AWS root's default `~/.ssh` file dependency in
TFLint; validation supplies an inert temporary text fixture instead.

Offline validation used no Kubernetes context, no cloud credentials, no apply,
and no mutating AWS/gcloud command. Cloud spend created by this work: $0.
The PR must also have green GitHub checks before readiness is claimed.

Live status remains [AWS BLOCKED](spike-results-aws.md) and
[GCP BLOCKED](spike-results-gcp.md). Phase 1 has not started.
