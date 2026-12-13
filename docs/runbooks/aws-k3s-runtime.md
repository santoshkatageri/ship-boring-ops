# Disposable AWS K3s runtime; foundation retained

Status: prepared for review, **not provisioned or live-validated**. This is the
AWS portion of Phase 0, in Hyderabad (`ap-south-2`). Phase 0 acceptance still
requires [the spike protocol](phase0-spike.md); GCP remains separate and blocked.

The owner requested provision → validate → destroy, then explicitly instructed
**do not destroy foundation**. These lifecycles are separate:

| Retain | Destroy after validation, including failure |
| --- | --- |
| Foundation S3 buckets and their versions, native state locks, GitHub OIDC provider/state roles, budget | Dedicated spike VPC/routes/subnets/security groups, K3s instances/disks, Spot ASG and launch templates, join-secret metadata/value, node roles/profiles/policies, any S7 snapshots and restore resources |
| Administrative key `foundations/aws.tfstate` | Runtime key `spikes/aws-k3s.tfstate` becomes empty; keep its state history in the retained bucket |

Never run `destroy` from `aws-foundations` or apply the legacy `aws-dev` root.
Do not use `-target`, `-lock=false`, manual state removal, or delete the state
bucket. The guarded runner fixes the root to `aws-spike`, requires its exact S3
backend/key/account, default workspace, resource addresses and attribution tags,
and rejects foundation resource types. It checks a saved binary plan's SHA256
before applying. These safeguards supplement review; they do not grant approval.

## Approval and prerequisites

The original task requires owner phase approval in the PR before cloud mutation.
Keep that gate unless the owner explicitly waives it for a concrete reviewed plan.
The foundation apply was blocked by automatic approval review because that PR
approval was absent. A later foundation approval does not approve an unseen K3s
plan or a new IAM grant. Code/mocks may be reviewed while deployment is blocked.

1. Green Phase 0 checks and owner approval of the AWS runtime plan, scoped node
   IAM, infrastructure-pod metadata exceptions, spend cap and teardown deadline.
2. Approved foundation applied and state migrated to native S3 locking. This
   branch creates **no foundation resources**. Foundation preparation is PR #5.
3. Short-lived AWS profile, approved account/CIDR loaded privately, Hyderabad
   enabled, sufficient Standard/Spot vCPU quotas, and actual Spot eligibility.
4. A private working copy/directory and evidence directory outside Git. No real
   tfvars, plan, credential, kubeconfig or raw logs in Git.
5. An unlisted external vantage point for the firewall negative test. A stopped
   API or a test from the allowlisted source cannot prove that test.

The foundation's CI roles grant state access only, at their reviewed cluster keys.
They cannot deploy this spike or access its administrative spike key. Use approved
temporary human credentials for Phase 0; do not broaden those roles silently.

## Plan and apply only after approval

Set `AWS_PROFILE` to the approved browser-login profile. Load the actual account
ID and admin CIDR from private owner inputs into `TF_VAR_account_id` and
`TF_VAR_admin_cidrs` (JSON array). Run `aws sts get-caller-identity` and verify
the account. Copy `terraform/environments/aws-spike/backend.s3.tfbackend.example`
outside Git, replace `ACCOUNT_ID`, and chmod the file 0600. The foundation bucket
must already exist. No DynamoDB table is used.

```bash
umask 077
terraform -chdir=terraform/environments/aws-spike init \
  -backend-config=/absolute/private/path/aws-spike.s3.tfbackend
bash scripts/phase0/aws-runtime.sh plan-up /absolute/private/path/runtime-up.tfplan
```

Review the saved plan privately: resources, account, admin ingress, exact role
policies, AMI, size/Spot bounds, costs, and absence of foundation/NAT/LB resources.
Record its SHA256 and approval. Then apply **that exact plan**:

```bash
bash scripts/phase0/aws-runtime.sh apply-up /absolute/private/path/runtime-up.tfplan REVIEWED_SHA256
```

Default shape: one On-Demand t4g.medium server, encrypted 16-GiB root + 30-GiB
data disk, two public subnets with no NAT, and 0–2 encrypted 20-GiB Spot workers
chosen from same-shape ARM alternatives. Public IPv4 is billed per running node.
SSM administration exposes no SSH port/key. API ingress is admin-allowlisted.
Spot capacity is not guaranteed. See [pins/provenance](../../terraform/modules/aws-k3s/UPSTREAM.md).

Terraform creates join-secret **metadata only**. The server generates separate
server and agent-only tokens. It publishes the secure, CA-hashed agent token to
its one Secrets Manager secret only after API readiness. Workers read that one
value with node roles. Tokens never enter Terraform values, user-data or outputs.
Node-local token files remain root-only. Never print them in SSM/CI output.

## Validation checkpoints

Use SSM Run Command/Session Manager on the instance IDs from `terraform output`.
Keep command inputs/results and timestamps private. Execute reviewed `k3s kubectl`
commands on the permanent server rather than transferring its admin kubeconfig
through SSM output. Transfer only reviewed public probe manifests/scripts through
structured SSM parameters; no credentials in command bodies. Never print the
join value, server token, metadata credentials or admin kubeconfig.

- Wait for cloud-init success, `/opt/havcon-bootstrap/complete`, SSM Online,
  API `/readyz`, one Ready server, and CA rollout. Capture effective service
  flags, binary versions and non-secret configuration for S1.
- Run the S1, S2, S4, S6 and firewall checks in the spike protocol. CA must cause
  0→1→0; manually changing ASG capacity is not a CA pass. Compare provider IDs
  with real group membership. Remove metadata jobs before scale-down.
- CA uses host networking on the permanent server to obtain its narrowly scoped
  ASG write permissions. NTH uses host networking only on Spot workers, IMDS
  mode and no ASG mutation permissions. These are explicit infrastructure-pod
  exceptions; test ordinary pod isolation on both server and worker. IMDSv2
  required + hop limit one + IPv6 disabled is a candidate control, not a test result.
- The NTH installation is pinned, but selected-node AEMM mock release/configuration
  remains an open S4 prerequisite. Do not invent an interruption result or run an
  unreviewed mock against all nodes. Any failed/unsupported check is recorded as
  BLOCKED/FAIL and followed by runtime cleanup.

## S7: quiesced disk backup and isolated restore

This second stage is disabled by default. Keep original K3s stopped throughout
backup/restore; first ensure cloud ASG desired/actual size zero and one original
server. Create a non-secret ConfigMap marker and record contents/UID privately.
Scale CA to zero, wait for its pods to terminate, stop K3s, run the installed
`k3s-killall.sh` to stop remaining container processes, and `sync`. Confirm the
service and container processes are stopped. Preserve the successful SSM command
result/time; `backup_quiesced=true` is an operator attestation, not an automated
proof of consistency.

Set private `TF_VAR_enable_backup=true` and `TF_VAR_backup_quiesced=true`. Make,
review and apply a new `plan-up`; it must only create the encrypted data-volume
snapshot. Wait for snapshot completion. Then set `TF_VAR_enable_restore=true`
and repeat the create-plan review/apply for the isolated restore server/disk.
The narrow API SG is created in an existing default VPC; that VPC/subnet are
read-only data sources and are **never managed or deleted**. The original spike
VPC has no route to that default VPC. Restore has SSM permissions but no join-secret
API or autoscaling permissions. Its original CA remains disabled.

The full data disk contains SQLite, server token and encryption state. Restore
uses that same token/version, refuses to format a disk without ext4, and mounts
by the exact EBS volume serial/UUID. Verify `/readyz`, the non-secret marker's
contents/UID, K3s version, and encryption status on the fresh restore server.
Capture elapsed time and snapshot/disk metadata. Stale node records in the
restored database are expected; this checkpoint does not claim S1 node topology.
Never restart the original cluster to claim an isolated restore passed.

## Teardown and retained-foundation proof

After validation succeeds **or fails**, remove scratch workload/probe objects if
the API is reachable, then plan teardown of this root only. Keep the private
backup/restore flags used by the latest apply so state matches the reviewed stage.

```bash
bash scripts/phase0/aws-runtime.sh plan-down /absolute/private/path/runtime-down.tfplan
# Review the exact deletions and recorded plan SHA256.
bash scripts/phase0/aws-runtime.sh apply-down /absolute/private/path/runtime-down.tfplan REVIEWED_SHA256
terraform -chdir=terraform/environments/aws-spike state list
```

Require an empty managed runtime state and provider-side absence of all created
instances, ASG/LTs, volumes/snapshots, secret, node IAM and dedicated networking.
Identify them by the exact recorded resource IDs and stack/purpose tags, not just
by a broad project tag. ASG-created worker instances/volumes must also be gone.
Verify the default VPC/subnet still exist unchanged. Separately verify foundation
buckets/versioning/public blocks, OIDC/state roles, budget and foundation state
still exist. Do not run a foundation destroy as part of any exit path.

If cleanup fails, retain state/evidence and report exact remaining resource IDs;
never mark Exit PASS from an empty plan alone. Leave the runtime state key and
its object versions in the retained bucket. Check delayed usage/billing afterward.
On resume, use a fresh saved plan against this same empty runtime state, with
current owner inputs and short-lived credentials. Reuse the retained foundation.
