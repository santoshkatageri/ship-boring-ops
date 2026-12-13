# Phase 0 offline validation evidence

Updated 2026-12-13 on `codex/phase0-k3s-spike`, branched from `main` at
`8528b2ba7608d3a9e4458ca90297de533128e25d`.

The expanded validator is `bash scripts/phase0/validate.sh`. Local checks passed
in stages after correcting mock fixtures. The full first run reached mock tests;
those initially failed because a volume-ID fixture was missing, then all five
passed after correction. The remaining checks were completed separately. GitHub
CI runs the complete command on the published head. No live cloud acceptance is
inferred from these results.

| Check | Observed result |
| --- | --- |
| Python regressions | 25 passed: original 17 probe checks plus 8 runtime-boundary checks covering foundation/wrong state keys, accounts, locking, unrelated/default resources, missing tags, ASG tag schema, partial plans and replacements. |
| Shell syntax | Metadata probe `sh -n`; new bootstrap/guarded runner `bash -n`: passed. Bootstrap not executed on a real VM. |
| Terraform format | `terraform fmt -check -recursive terraform`: passed. |
| Terraform init/validate | Temporary copies of `aws-dev`, `local-dev`, `aws-spike`; authenticated platform checksums, backend disabled; all valid. Existing lockfiles unchanged. |
| AWS mock plan tests | 5 passed: metadata/disk/API/IAM/Spot/user-data-size contract; reject broad API CIDR, restore without backup, unquiesced snapshot and wrong account. No AWS API authentication or real resource plan. |
| TFLint | All three roots: passed, default Terraform rules. Legacy AWS SSH-file expression uses an inert text fixture. |
| Ansible lint | Read-only Phase 0 verifier, run from `ansible/`: 0 failures/warnings, 2 files, production profile. Existing roles unchanged. |
| Strict kubeconform | Four probe builds: 9 valid; pinned CA/NTH bundle: 10 valid. No invalid/errors/skips. |
| Gitleaks | Redacted directory scan: no leaks. No tokens, real inputs, plans or state committed. |
| Cloud execution | No account-backed runtime plan, apply, cluster call or resource creation. S1/S2/S4/S6/S7/Exit remain unexecuted. |

Tools: Terraform 1.16.4, AWS provider 6.75.0, Python 3.12, TFLint 0.60.0,
Kustomize 5.7.1, kubeconform 0.7.0, Gitleaks 8.24.3, ansible-lint 25.12.0,
ansible-core 2.19.4. Tool installation verifies official checksums. Temporary
provider-platform hashes are added outside Git; CI has no cloud credentials,
OIDC permissions or deployment job.

The new root/module, scripts, runbook and this evidence are Phase 0 preparation.
Protected paths (`.abacus.donotdelete`, `envs/`, local-dev, app-of-apps, existing
Terraform/Ansible implementations) remain unchanged. The legacy AWS NAT/bastion
module must not be applied for this design.

Foundation code is in separate PR #5 and awaiting its owner phase-approval gate.
The owner explicitly requires retaining foundation resources. Only the spike
root may be destroyed after validation; native S3 state history remains retained.
[AWS live result](spike-results-aws.md) and [GCP live result](spike-results-gcp.md)
remain BLOCKED. Neither local checks nor green CI count as a Phase 0 live pass.
