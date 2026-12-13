# AWS Phase 0 result

**BLOCKED / NOT EXECUTED**, 2026-12-13. Region: `ap-south-2`; intended env tag:
`preprod`. Account/region and private owner inputs are verified outside Git.
A disposable provisioning root is prepared with matching K3s/CA pins, NTH,
SSM administration and optional isolated disk restore. No account-backed runtime
plan/apply, owner phase approval or live acceptance evidence is recorded.

| Check | Status | Evidence / next evidence required |
|:--|:--|:--|
| S1 | BLOCKED | Offline node checker and read-only Ansible verifier exist; runtime provider IDs, effective config and ASG membership are not collected. |
| S2 | BLOCKED | Scale probe renders; require initial group=0, Pending pod, group=1/Running, group=0, timestamps and CA logs. |
| S3 | N/A | GCP result is separate. |
| S4 | BLOCKED | AWS's AEMM procedure verified; NTH is pinned; selected-node AEMM release/setup remains open. No interruption was injected. |
| S5 | N/A | GCP result is separate. |
| S6 | BLOCKED | Metadata probe regressions pass locally; require node IMDS settings, host positive control, pod negative result and permanent-node isolation design. |
| S7 | BLOCKED | Quiesced EBS snapshot/isolated-restore Terraform is prepared; no snapshot, scratch restore or marker check was run. |
| API negative test | BLOCKED | Need concurrent allowed-source success and unlisted-source timeout against the live API. |
| Exit | NOT APPLICABLE YET | This work created no cloud resources. No destroy/listing evidence exists; do not interpret this as a completed teardown check. |

Run commands and evidence requirements: [spike protocol](phase0-spike.md) and
[AWS runtime lifecycle](aws-k3s-runtime.md). Foundation resources are explicitly
retained; only the disposable root may be destroyed.
Research/unknowns U2, U6 and U9: [research record](phase0-research.md).

Cost attributable to this work: **$0 cloud spend**, no resources created. The
future spike estimate and live spend remain unknown against the $50/month ceiling.
Phase 1 foundation code is prepared separately; this record does not satisfy
the Phase 0 live exit criteria or approve any deployment.
