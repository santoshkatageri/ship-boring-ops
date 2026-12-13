# Phase 0: preparation and evidence protocol

Status, 2026-12-13: **preparation only; live acceptance is blocked**. This branch
starts at `main` (`8528b2b`), not the design branch. The reference is
[design PR #3](https://github.com/santoshkatageri/ship-boring-ops/pull/3), specifically
[implementation spec at 08a9ffa](https://github.com/santoshkatageri/ship-boring-ops/blob/08a9ffab8b69bcb68da144b277ff0a3016875cc8/docs/design/implementation-spec.md).
The design documents are not copied or merged into this branch.

## Boundary and prerequisites

This PR provides verification tools, scratch workloads, and a separate disposable
AWS K3s runtime root. The AWS module/bootstrap and CA/NTH installation are prepared;
no cloud spike has run. See [AWS lifecycle and retained-foundation runbook](aws-k3s-runtime.md).
Do not apply the existing `aws-dev` root: it creates a bastion and NAT Gateway.

AWS account, Hyderabad enablement and private owner inputs were verified outside
Git. K3s v1.36.7+k3s1 / CA v1.36.2 / NTH v1.25.7 are pinned; runtime compatibility
is unproven. GCP project/billing inputs, selected-node AEMM setup and live acceptance
remain open in [the research record](phase0-research.md). Before cloud mutation,
the original task requires concrete owner phase approval in the PR unless the
owner explicitly waives that gate. Foundations are prepared separately in PR #5.
**Foundation resources must remain after runtime validation and teardown.**

Owner inputs requested in the PR:

- GCP project ID, billing account, credit currency/type, trial status and available quotas.
- AWS account ID and confirmation Hyderabad is enabled. The documented console route
  is account name → **Account** → **AWS Regions** → select Hyderabad → **Enable**.
  Use [AWS Account Management instructions](https://docs.aws.amazon.com/accounts/latest/reference/manage-acct-regions.html),
  including the different flow for an Organizations member account.
- Admin source CIDR, owner approval for the spike, per-cloud spend cap and teardown deadline.
- Confirm `havcon-io` teams (`platform-admins` / `viewers` remain proposals), D4
  (Backstage now/later), D10 (credit-expiry action), and USD budget currency.
- Before DNS work, confirm the owner will create the Cloudflare zone-scoped DNS-edit
  token and deliver it directly to the approved secret store. Never paste it into a PR.
  No Cloudflare token or DNS change is needed for these scratch probes.

## Checks that run without accounts

Use Python 3.12, Terraform 1.16.4, and a temporary virtual environment:

```bash
python3.12 -m venv /tmp/havcon-phase0-venv
/tmp/havcon-phase0-venv/bin/pip install ansible-lint==25.12.0 ansible-core==2.19.4
python3.12 scripts/phase0/install-check-tools.py --directory /tmp/havcon-phase0-bin
export PATH="/tmp/havcon-phase0-venv/bin:/tmp/havcon-phase0-bin:$PATH"
bash scripts/phase0/validate.sh
```

The installer verifies official release SHA256 lists. The script runs probe
regressions, Terraform formatting and validation of temporary copies of existing
roots (backend off), mocked AWS spike security/negative tests, TFLint, lint for the new read-only Ansible role, four Kustomize
builds plus pinned CA/NTH manifests with strict kubeconform validation, and redacted secret scanning. It never
contacts a cluster or a cloud account. Provider/schema downloads need internet.
The existing lockfiles contain only macOS hashes. `terraform providers lock`
adds authenticated checksums for the runner's platform in the temporary copies,
then `init -lockfile=readonly` and validation run there. Provider selections stay
locked; the repository lockfiles are never rewritten.
For the legacy AWS root, TFLint receives a temporary text fixture for its
`file(ssh_public_key_path)` expression. No real SSH key is read or generated.
The CI workflow has `contents: read`, no OIDC permission, no cloud credentials,
and no deployment job. Repository-wide lint expansion remains Phase 1 F4 work.

The new `aws-spike` root has account-free Terraform **mock** plan tests, not an
account-backed deployment plan. Existing roots retain backend-disabled schema checks.
Do not use fake credentials to run real cloud providers or claim mocks prove capacity.

## Live checks after approval and provisioning

Every command below targets an **explicit, throwaway** kubeconfig and context.
Never select the kind/local-dev context. Set private paths outside Git:

```bash
export KUBECONFIG=/absolute/private/path/to/spike.kubeconfig
export CTX=approved-throwaway-context
export EVIDENCE=/absolute/private/path/to/phase0-evidence
mkdir -p "$EVIDENCE"
chmod 700 "$EVIDENCE"
kubectl --context "$CTX" version > "$EVIDENCE/versions.txt"
```

Raw logs, provider data, state, kubeconfigs and tokens stay private. Review and
redact before publishing excerpts; commit only result summaries. Record command,
UTC timestamp, release pins, cloud/region, expected result and observed result.
Do not mark S1–S7 PASS based on the offline regression tests below.

### S1 / S3: provider IDs

On every candidate server, the base K3s YAML must disable the built-in cloud
controller and ServiceLB. Every server and agent must have its cloud-specific
`kubelet-arg: provider-id=...` supplied from metadata at boot. An external CCM is
not assumed by this verifier. Do not set `cloud-provider=external` without a
working CCM. For both clouds validate the runtime ID, including the permanent node.

Use a private Ansible inventory defining `phase0`, `phase0_cloud`,
`phase0_node_role`, and `phase0_k3s_version` (exact approved release):

```bash
cd ansible
ansible-playbook -i /absolute/private/path/to/inventory.yml playbooks/phase0-verify.yml --check
cd ..
kubectl --context "$CTX" get nodes -o custom-columns=N:.metadata.name,P:.spec.providerID
kubectl --context "$CTX" get nodes -o json > "$EVIDENCE/nodes.json"
python3 scripts/phase0/check_nodes.py --cloud aws --expected-count 2 "$EVIDENCE/nodes.json"
# For GCP, use the owner's project ID, not a project number:
python3 scripts/phase0/check_nodes.py --cloud gcp --project-id "$PROJECT_ID" \
  --expected-count 2 "$EVIDENCE/nodes.json"
```

Run only the command for the current cloud. Use expected count 1 at pool size 0,
2 at size 1, and 3 only at size 2. The checker rejects empty/missing nodes,
`k3s://` IDs, wrong regions/projects, duplicates, NotReady nodes, missing spot
taints and unexpected server/worker counts. It outputs only selected node fields.
Ansible verifies the base config and binary version; it cannot prove that later
drop-ins/CLI flags did not override them. Capture the effective service arguments
privately, and redact tokens before review. Compare worker IDs with actual ASG/MIG
membership and save CA logs. A valid-looking provider ID alone does not prove CA.

### S2 / S3: scale 0 → 1 → 0

First prove the cloud group has size/desired size 0, one Ready permanent server,
pool maximum 2, and CA `--max-nodes-total=3`. CA must run on the permanent server.
Record the group definition, CA image/arguments and permission policy. For GCP,
do not run a second Compute Engine autoscaler against the MIG.

Start node/pod watch commands in separate terminals and capture timestamped output:

```bash
kubectl --context "$CTX" get nodes -w > "$EVIDENCE/nodes-watch.txt"
kubectl --context "$CTX" -n phase0-spike get pods -w > "$EVIDENCE/pods-watch.txt"
```

Apply only the scale probe; do not install the metadata Job during this check:

```bash
kubectl --context "$CTX" apply -k platform/spikes/scale
kubectl --context "$CTX" -n phase0-spike get events --sort-by=.metadata.creationTimestamp
kubectl --context "$CTX" -n phase0-spike rollout status deployment/scale-probe --timeout=600s
kubectl --context "$CTX" get nodes -o json > "$EVIDENCE/nodes-scale-up.json"
kubectl --context "$CTX" -n kube-system logs deployment/cluster-autoscaler --timestamps \
  > "$EVIDENCE/ca-scale-up.log"
kubectl --context "$CTX" -n phase0-spike scale deployment/scale-probe --replicas=0
```

`cluster-autoscaler` is the pinned spike installation name. Wait for
the configured CA scale-down delay, then save the group state, node snapshot and
CA logs again. PASS requires Pending → Running with exactly one added worker,
then the cloud group back at 0 and only the permanent node left. Save failure
events as evidence, too. Do not manually resize the group to claim a CA pass.

### S4 / S5: interruption

Scale the probe back to 1. Save its pod UID, worker provider ID and container logs
while streaming node events. For S4 use the
[AWS-documented AEMM procedure](https://github.com/aws/aws-node-termination-handler/blob/main/docs/aemm_interruption_testing.md)
with pinned, verified AEMM/NTH releases, IMDS mode and a fixed event time. Limit
the mock-configured NTH to the selected spot test node; do not aim a mock at all
nodes or the server. That document confirms `instanceMetadataURL` and
`aemm.spot.time`; the selected-node AEMM mock setup remains blocked until its own pinned release
and node-selection values are verified. The real-IMDS NTH DaemonSet is prepared. Restore NTH to real IMDS after the test.

For S5 use an approved Spot VM stop as permitted by the spec. Before execution,
review the concrete `gcloud compute instances stop` command with project, zone
and exact spot-node name. Capture kubelet/systemd journal, pod SIGTERM timestamp,
replacement pod UID/node, and notice timing. A stop tests graceful shutdown;
it does not establish the real preemption notice duration. Record that limitation.
A manual `kubectl drain` is not interruption evidence. Neither mock nor stop
has been executed in this PR.

### S6 / U6: metadata isolation and negative controls

The script never prints a token or response body. On the selected VM host,
through the approved SSM/IAP session, first run a positive control:

```bash
sh probe-metadata.sh aws reachable   # or gcp reachable; copy the reviewed script privately
```

Require HTTP 200 from the host, working HTTPS egress from the pod, then blocked
metadata from an ordinary, non-hostNetwork, non-privileged pod on a spot node:

```bash
kubectl --context "$CTX" apply -k platform/spikes/metadata/aws  # or metadata/gcp
kubectl --context "$CTX" -n phase0-spike logs -f job/metadata-probe
kubectl --context "$CTX" -n phase0-spike get job metadata-probe -o yaml
```

For AWS, save `aws ec2 describe-instances --region ap-south-2 --instance-ids
"$SPOT_INSTANCE_ID" --query 'Reservations[].Instances[].MetadataOptions'` output.
Require `HttpTokens=required`, hop limit 1 and IPv6 IMDS disabled. If IPv6 IMDS is
enabled, stop and extend the probe to that documented endpoint before accepting S6.
The IMDSv2 PUT must be blocked; an unauthenticated GET returning 401 is not proof.

For GCP, the candidate control is a NetworkPolicy, not an invented hop-limit VM
argument. On an isolated scratch node/namespace, first run the Job **without**
the policy and require the intended failure (metadata responds; body discarded).
Then apply the candidate and rerun the Job:

```bash
kubectl --context "$CTX" apply -k platform/spikes/metadata/isolation
kubectl --context "$CTX" -n phase0-spike delete job metadata-probe
kubectl --context "$CTX" apply -k platform/spikes/metadata/gcp
kubectl --context "$CTX" -n phase0-spike logs -f job/metadata-probe
```

Require a Completed Job after policy enforcement, the prior failure without it,
and the host positive control still passing. Verify no other policies grant the
same destination: Kubernetes policies are additive. This policy denies IPv6
egress entirely. It covers only `phase0-spike`; it is not a full cluster policy
or a guarantee for hostNetwork/privileged pods. U6 remains open until exercised
on the chosen K3s release. Remove the Job/policy before the scale-down check.

### API firewall negative check

On the approved admin source, `nc -vz "$SPIKE_API_IP" 6443` must succeed. From
an unlisted external source, `nc -vz -w 5 "$SPIKE_API_IP" 6443` must time out.
Save both transcripts and the firewall rule. Refusal caused by a down API is not
a firewall pass; keep the allowed-source control simultaneous. Test public SSH
is blocked as well. Do not open 6443/22 globally to make setup easier.

### S7 and Exit

Candidate: provider-managed disk snapshots authenticated with short-lived human
SSO/impersonation or an instance role/service account. No interoperability keys.
Before snapshotting, stop K3s and flush writes for a consistent scratch backup.
The server token must be retained with the data, privately. Restore into an
isolated scratch server using the same K3s release; verify API readiness and a
previously created non-secret ConfigMap marker. Save marker contents/UID, snapshot
and restored-disk metadata, status output, elapsed time and the scoped IAM policy.
An API reporting a snapshot READY is not a successful restore.

AWS snapshot/restore Terraform is now prepared behind explicit second-stage flags;
follow the quiescence and isolated-restore procedure in [the AWS runbook](aws-k3s-runtime.md).
GCP snapshot/restore remains unimplemented. Neither has been exercised live. See
[K3s backup requirements](https://docs.k3s.io/datastore/backup-restore),
[AWS restore procedure](https://docs.aws.amazon.com/ebs/latest/userguide/ebs-restoring-volume.html),
and [GCP snapshot consistency](https://docs.cloud.google.com/compute/docs/disks/snapshot-best-practices).
Restoring temporarily adds a scratch server: first return workers to 0 so the
approved 3-node cloud ceiling is respected.

Exit requires a reviewed Terraform destroy of **only the spike root**, its log,
and provider-side listings for instances, ASG/MIG/templates, disks, snapshots,
addresses, secrets, IAM and network resources created by that root. Check all
four required attribution tags/labels. Stopped VMs, retained disks/snapshots and
static IPs are not destroyed. Record total spend and check billing again after
usage arrives. No destroy command was run here because nothing was provisioned.
Keep both result files BLOCKED until the live evidence and teardown are complete.
Retain foundation resources and state history; the runtime destroy must never
target foundation state, the budget, OIDC provider or state-access roles.
