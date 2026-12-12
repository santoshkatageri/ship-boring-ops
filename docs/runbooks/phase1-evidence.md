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

GitHub API reads confirmed repository ID `1489582095`, owner ID `20514511`, and
an empty protected-environment listing. These are public identity/configuration
observations, not successful federation or environment protection evidence.

F1/F2 live backend access, real JWT denial, F3 notification delivery and quota
reductions remain unexecuted. The manual state-access workflow was not dispatched.
Phase 0 runtime proof remains pending. No phase is declared deployed or complete
by these offline checks; see [execution protocol](phase1-foundations.md).
