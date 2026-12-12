# Phase 1 foundations: review and execution protocol

Status, 2026-12-12: **code preparation; not applied**. This branch starts from
`main` at `8528b2b`. Phase 0 remains open in
[PR #4](https://github.com/santoshkatageri/ship-boring-ops/pull/4). Later-phase code
is prepared separately at the owner's request; that does not approve cloud
execution or turn the unexecuted spike checks into passes.

## Resources and boundaries

- `terraform/modules/aws-foundations` creates two versioned, encrypted, private
  S3 state buckets in `ap-south-2`, one each for `mgmt` and `preprod`; bucket ACLs
  are disabled, HTTP access is denied, and destruction is prevented. Both clusters'
  state is outside the GCP trial project. Losing the AWS account would still lose
  access: D10 must include a durable export/retention decision.
- AWS GitHub OIDC uses a separate role per GitHub environment. Each role can list
  its own bucket, read/write its exact cluster state object and manage only its
  corresponding `.tflock` object. It cannot delete state, read another cluster's
  bucket or deploy EC2/IAM resources. No IAM access key is created.
- `terraform/modules/gcp-foundations` enables the required identity/budget APIs,
  creates a WIF provider and a service account, and binds the exact repository's
  numeric ID to `roles/iam.workloadIdentityUser`. The provider additionally pins
  the repository name, owner ID, `mgmt` subject and `refs/heads/main`. No project
  Editor/Owner or deployment role, or service-account key, is granted. Future
  deployment permissions need their own reviewed policy.
- Budgets: AWS $50/month with actual alerts at 25/35/45 and forecast at 45; GCP
  $100/month with actual alerts at 50/70/90% and forecast at 90%. Credits are
  excluded so promotional credit cannot hide consumption. The AWS budget covers
  the approved account; the GCP budget covers the number looked up from the
  approved project ID. GCP notifications use an explicit email channel plus the
  default billing IAM recipients. Verify the channel if the API reports UNVERIFIED.
- No VM, ASG/MIG, load balancer, NAT, database, DNS record, Cloudflare token or
  cluster bootstrap is included. Pool caps and quota reductions are not claimed
  implemented by a budget. Existing `envs/*`, kind, platform and app-of-apps are
  unchanged.

Each supported AWS tag and GCP notification-channel user label uses
`project=havcon`, `env=mgmt|preprod`, `owner=santoshkatageri`, `managed-by=terraform`.
S3 configuration subresources and inline IAM policies inherit their parent
association. GCP API enablement, service accounts, IAM bindings, WIF objects and
billing budgets do **not** expose general resource labels in this provider API;
names/descriptions identify them where supported. This API limitation is an
explicit review item; unsupported `labels` arguments are not invented.

## Offline verification

Use Terraform 1.16.4 and Python 3.12. Install the pinned Ansible collections and
lint tools in an isolated environment, then:

```bash
python3 scripts/checks/install-tools.py --directory /tmp/havcon-foundation-bin
ansible-galaxy collection install -r ansible/requirements.yml
export PATH="/tmp/havcon-foundation-bin:$PATH"
bash scripts/checks/foundations.sh
```

CI has `contents: read` and no OIDC permission. Tests in both new roots declare
`mock_provider` and `command = plan`: no credentials, real account reads, apply,
or saved cloud plan are needed. Fixtures use fictional IDs and `example.invalid`
email, not real `.tfvars`. Contract tests check state isolation/locking,
privacy/versioning, scoped trust, lack of deployment privileges, budgets before
credits, and invalid-input rejection. They do not prove real STS/WIF denial.

Validation also lints every existing Ansible playbook and strictly validates all
five existing environment Kustomize builds. Full platform/Argo CRD schema
validation remains a separate extension; this workflow does not silently skip
unknown schemas or declare those remote installs validated. The EC2 Ansible lint
fixes add pipeline error propagation, accurate command change reporting and
format/name fixes. Firewall CIDR aliases preserve existing inventory overrides.
An offline regression proves a failed K3s installer download returns nonzero for
both server and agent. No Ansible playbook is executed against nodes.

## Required owner inputs and prerequisites

Before an account-backed plan or any apply, record approval in the phase PR and:

1. Confirm AWS account ID and Hyderabad enabled; existing matching S3 buckets,
   budget or GitHub OIDC provider must be reconciled/imported under review rather
   than duplicated or replaced. Confirm the account is appropriate for the
   account-wide $50 budget.
2. Supply the existing GCP project ID and linked billing account; confirm USD,
   credit type, remaining credits and API permissions. The project number is
   looked up, not guessed from an unrelated project or supplied separately. A
   data-source postcondition rejects a project linked to another billing account.
3. Supply the budget email recipient privately or as an owner-approved non-secret
   input; confirm notification delivery. Do not put real `.tfvars` in Git.
4. **Protect `mgmt` and `preprod` GitHub environments before enabling AWS
   trust.** At the owner's request on 2026-12-12, both environments were created
   with a branch policy allowing only branch `main` and required reviewer
   `santoshkatageri`. Self-review is allowed so the owner can approve a manually
   dispatched job. Read-back verified both policies. Recheck them before apply;
   this configuration is not proof of successful OIDC or a wrong-branch denial.
5. AWS's supported GitHub conditions are `aud` and `sub`. An environment subject
   does not also encode the branch, so AWS trust depends on the GitHub environment
   branch policy. An unsupported `token...:ref` IAM condition is not a substitute.
   The manual workflow's `if main` is useful but is not itself the security boundary.
6. Confirm retention/export after credit expiry (D10), the GCP project eligibility
   and quotas, and the Phase 0 execution/results needed before cluster deployment.
   `havcon-io` team names, Backstage timing (D4), admin CIDR and future scoped
   Cloudflare token delivery remain the original programme inputs; no DNS token
   is required for these foundations.

## Bootstrap, state access and acceptance evidence

Use a human SSO/impersonation session with temporary credentials for the initial
bootstrap, **after PR approval**. Do not create a long-lived cloud key to solve
bootstrap identity. Keep bootstrap state in a private directory on an encrypted
disk; do not run initial apply from a synced project directory. Inspect the
account-backed plan before applying. This agent has not run such a plan/apply.

The AWS foundation root declares an encrypted S3 backend with native locking
(`use_lockfile = true`). Its first bootstrap needs a temporary local-backend
override in a private copy because its buckets do not exist yet. After approved
creation, remove that override and migrate to `foundations/aws.tfstate` in the
preprod state bucket. Follow [the S3 bootstrap and migration procedure](aws-s3-state.md).
The GCP foundation root still needs a separately reviewed administrative backend;
the AWS change does not claim that its state has been migrated.
The CI state-only roles deliberately cannot administer foundation state or change
their own trust. They cover only `mgmt/cluster.tfstate` or `preprod/cluster.tfstate`
and the corresponding `.tflock` object. No DynamoDB locking table is used.

After owner approval/provisioning and owner merge, configure non-secret GitHub
environment variables: `AWS_ACCOUNT_ID` for both environments, and
`GCP_WORKLOAD_IDENTITY_PROVIDER` / `GCP_TERRAFORM_SERVICE_ACCOUNT` for `mgmt`, using
the outputs. Manually dispatch **Verify foundation state access** for each
environment. It obtains short-lived AWS credentials, initializes an isolated S3
backend with native locking configured, and for `mgmt` requests a short-lived
GCP token without writing a credential file. It never applies infrastructure or
prints tokens, uploads raw state or creates deployment permissions. No dispatch
has been performed by this agent.

| Check | Runnable evidence after approval | Present status |
|:--|:--|:--|
| F1 | Successful manual state-access run for both environments; S3 versioning/public-access/encryption listings and separate backend outputs. Rehearse lock contention using a harmless reviewed scratch state/key and role; do not test concurrent writes against cluster state. | Code and mocked plans only; live init/locking pending. |
| F2 | Allowed main/environment job authenticates. Same audience/role requested from another repository must be denied by STS. A disallowed branch must be rejected by GitHub's environment policy; GCP also rejects a wrong ref in its provider condition. Save redacted denial messages and environment policy configuration. | Offline contract/invalid-input tests only; no real JWT negative test or environment creation. |
| F3 | Budget listings show all four thresholds per cloud, credits excluded; deliver a test notification and record recipient confirmation. Export applied CPU/Spot/IP quotas, cloud group maximum 2 and CA max total 3 when those resources exist. | Budget code prepared; delivery, quota reduction, ASG/MIG/CA caps not applied. |
| F4 | `bash scripts/checks/foundations.sh` and the Phase 1 CI job pass; no secrets in the changes. | Verified by offline checks; link the successful job in the PR. |

## Quota and tagging unknowns

Do not lower an arbitrary CPU quota in an unknown account/project. Identify the
actual on-demand/Spot CPU, external IP and regional limits first and confirm the
other workloads in their scope. [GCP quota management](https://docs.cloud.google.com/docs/quotas/view-manage)
supports decreases, but project-specific quota IDs and dimensions are not known.
[AWS's documented increase API](https://docs.aws.amazon.com/servicequotas/latest/userguide/request-quota-increase.html)
requires a larger value; it is not a verified decrease mechanism. The decrease
procedure/support outcome is an open item. No guessed quota code or bogus
"lower quota" Terraform resource is included.

ASG max 2 and CA total 3 belong to the subsequent cluster code; GCP's additional
hard-cap mechanism remains a Phase 0 design item. Budgets alert and do not stop
spending. Untaggable API objects and bootstrap state migration must be reviewed
explicitly before considering F1/F3 complete.

## Sources and cost

Provider pins and resource arguments were checked against official provider
documentation and installed provider schemas:

- [AWS provider v6.75.0 resource docs](https://github.com/hashicorp/terraform-provider-aws/tree/v6.75.0/website/docs/r),
  [S3 backend locking/permissions](https://developer.hashicorp.com/terraform/language/backend/s3),
  [GitHub OIDC on AWS](https://docs.github.com/en/actions/how-tos/secure-your-work/security-harden-deployments/oidc-in-aws).
- [Google provider v8.12.0 resource docs](https://github.com/hashicorp/terraform-provider-google/tree/v8.12.0/website/docs/r),
  [project data source](https://github.com/hashicorp/terraform-provider-google/blob/v8.12.0/website/docs/d/project.html.markdown),
  [GCP deployment federation](https://docs.cloud.google.com/iam/docs/workload-identity-federation-with-deployment-pipelines),
  [official Google authentication action](https://github.com/google-github-actions/auth/tree/v3).

This work creates **$0 cloud spend** because nothing was provisioned. After
approval, storage bytes/versions and S3 requests contribute to AWS usage; enabled
APIs, identities and budgets do not imply a VM or a fixed compute charge. No
unsupported numerical price estimate is claimed. Confirm the complete estimate,
alert billing and credit eligibility before apply. Monthly programme ceilings
remain $50 AWS and $100 GCP; the GCP Spot cost issue recorded in Phase 0 remains.
