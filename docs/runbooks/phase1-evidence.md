# Phase 1 offline evidence

Run on 2026-12-12 using `bash scripts/checks/foundations.sh`: **exit 0**.
No cloud credentials, account-backed plan, apply or cloud resource was used.

| Check | Observed result |
|:--|:--|
| Terraform format | `terraform fmt -check -recursive terraform`: pass. |
| AWS foundation | Init with backend disabled and read-only lockfile, validate, 2 plan-only mocked test runs: pass. |
| GCP foundation | Init with backend disabled and read-only lockfile, validate, 3 plan-only mocked test runs: pass, including rejection of a project linked to another billing account. |
| State/trust tests | Separate locked state, private/versioned/ACL-disabled/encrypted storage; environment/repository/audience scopes; no wildcard state permissions or deployment permissions; invalid account/project rejected. |
| Budget tests | Exact actual/forecast thresholds, $50 AWS/$100 GCP, promotional credits excluded, GCP project number derived from selected project. |
| TFLint | Both new roots: pass with fictional inputs. |
| Ansible lint | All existing playbooks and referenced roles: 0 failures, 0 warnings; production profile. Collections pinned in `ansible/requirements.yml`. |
| Installer regression | 1 test with server and agent cases: a failed mocked HTTP download exits nonzero even if the receiving shell exits zero. No installer or playbook ran on a node. |
| Kustomize/kubeconform | dev 5, staging 5, prod 6, prod-dr 5, local-dev 4: 25 valid, 0 invalid, 0 errors, 0 skipped. Existing manifests unchanged. |
| Gitleaks | No leaks found. |

Terraform 1.16.4; providers AWS 6.75.0 and Google 8.12.0; Python 3.12;
ansible-core 2.19.4; ansible-lint 25.12.0; community.general 11.4.1;
ansible.posix 2.1.0; TFLint 0.60.0; Kustomize 5.7.1; kubeconform 0.7.0;
Gitleaks 8.24.3. New provider locks include signed macOS ARM and Linux AMD64
package checksums. Existing Terraform modules/roots and their locks are unchanged.

GitHub API reads confirmed repository ID `1489582095`, owner ID `20514511`.
The initially empty environment listing was superseded by the owner's later
OIDC setup request: both `mgmt` and `preprod` now require owner deployment review
and allow only branch `main`; the REST API read-back verified those controls.
This does not prove federation or a live wrong-branch denial.

## Native S3 locking follow-up

The owner requested native S3 state locking. The AWS foundation root now declares
an encrypted S3 backend with `use_lockfile = true`. Administrative state uses
`foundations/aws.tfstate`, separately from the CI cluster keys. A private local
override is documented only for creating the initial bucket; it must be removed
before migration. No DynamoDB table or DynamoDB permission was added.

The full foundation check script was rerun after this change with real cloud
credentials disabled: exit 0. All five mocked Terraform plan runs passed, including
new assertions for native lock-object permissions, no state-delete grant and no
CI access to administrative state. Terraform validation/TFLint, Ansible lint,
installer regression, all 25 manifest resources and redacted secret scanning
passed again. The harmless bootstrap override and an account-backed plan are
checked privately before execution; none of these checks migrates real state.

An account-backed AWS foundation plan using owner-provided private inputs and
temporary browser credentials reported 18 creates, 0 updates, 0 deletes. It is
not a cluster plan and has not been applied. Raw output and the saved plan remain
outside Git because they contain the real notification recipient. No AWS trust
or state bucket was provisioned by the read-only plan.

F1/F2 live backend access/locking, real JWT denial, F3 notification delivery and
quota reductions remain unexecuted. The manual state-access workflow was not dispatched.
Phase 0 runtime proof remains pending. No phase is declared deployed or complete
by these offline checks; see [execution protocol](phase1-foundations.md).
