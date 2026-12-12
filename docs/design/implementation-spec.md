# Implementation spec for Codex: mgmt (GCP) and preprod (AWS) K3s

Companion to [mgmt-and-preprod-k3s.md](mgmt-and-preprod-k3s.md), which holds the reasoning and the verified facts.
This file is what to build and how to know it is done. It contains no Terraform, Ansible or manifests on purpose.

## Ground rules for the implementer

1. Nothing is applied to a cloud account until Santosh has approved the phase in a PR comment and supplied the accounts (decisions D1 to D9 in the design doc). Until then, deliver code that passes `terraform validate`, `terraform plan` against a mock or no backend, `ansible-lint`, `kustomize build`, and `kubeconform`.
2. Do not use any API, flag or chart value you cannot find in primary documentation. If unsure, write it in the "Unknowns" list of the PR and stop at that item.
3. Items tagged **[spike]** in the design doc are Phase 0 and must be proven and written up (`docs/runbooks/spike-results-<cloud>.md`) before Phase 2 or 3 code relies on them.
4. One phase per PR. Never merge your own PR. Never commit secrets, kubeconfigs, tokens, state files or `.tfvars` with real values.
5. Reuse existing conventions: app-of-apps under `argocd-apps/<cluster>/`, overlays under `envs/<env>/`, Ansible roles shared across clouds, Terraform modules per cloud, `prod=true` set explicitly in prod overlays only.
6. Tag every cloud resource: `project=havcon`, `env=<mgmt|preprod>`, `owner=santoshkatageri`, `managed-by=terraform`.

## Requirements and acceptance checks

Each check must be runnable by a person and produce visible evidence (command output or a screenshot path) in the PR.

### Phase 0: spike (throwaway, destroyed afterwards)
| ID | Requirement | Acceptance check |
|:--|:--|:--|
| S1 | K3s server with `--disable-cloud-controller`; AWS agent nodes join with kubelet `provider-id=aws:///<az>/<instance-id>` | `kubectl get nodes -o custom-columns=N:.metadata.name,P:.spec.providerID` shows `aws:///` IDs for every node |
| S2 | Cluster Autoscaler scales an AWS spot ASG 0 to 1 to 0 with a pending test pod | Pod Pending, node appears, pod runs, node removed after scale-down delay; CA logs saved |
| S3 | Same as S1 and S2 on GCE (MIG, Spot VMs). If it fails, record exactly why and list the fallback | Result file states pass/fail and evidence |
| S4 | AWS NTH IMDS mode drains a node on a simulated spot interruption | Pod rescheduled; NTH log shows the event. Use AWS Fault Injection or the documented metadata mock; record which |
| S5 | GCP preemption: pods drained via kubelet graceful shutdown on instance stop | Test with `gcloud compute instances simulate-maintenance-event` or a stop; record behaviour and notice length |
| S6 | Pod on a spot node cannot reach instance metadata credentials | `curl` from a normal pod to the metadata endpoint fails (AWS hop limit 1, GCP equivalent) |
| S7 | Disk/etcd backup method for each cloud that avoids long-lived keys | Snapshot created and restored on a scratch cluster |
| Exit | All resources destroyed | `terraform destroy` log and cloud console/list command showing none left; total spend recorded |

### Phase 1: foundations
| ID | Requirement | Acceptance check |
|:--|:--|:--|
| F1 | Remote Terraform state per cluster (S3 or GCS), versioned, locked, access via OIDC-assumed role | `terraform init` works from GitHub Actions with no stored cloud keys |
| F2 | GitHub Actions OIDC trust: AWS IAM OIDC provider and GCP Workload Identity Federation, conditions pinned to repo `santoshkatageri/ship-boring-ops` and a GitHub environment | A workflow from another repo or an unprotected branch is denied (negative test in PR) |
| F3 | Budget alerts at GCP 50/70/90 of 100 and AWS 25/35/45 of 50, plus forecast alerts; lowered quotas; spot pools capped at 2 nodes, CA `--max-nodes-total` 3 | Budget objects listed; test alert received at the configured address |
| F4 | CI: `terraform fmt/validate`, `tflint`, `ansible-lint`, `kustomize build`, `kubeconform`, secret scanning | Workflow green on the PR |

### Phase 2: mgmt cluster (GCP)
| ID | Requirement | Acceptance check |
|:--|:--|:--|
| M1 | One permanent server VM plus a Spot MIG with min 0, max set from D6; API port limited to hub egress IP and admin IP | From an unlisted IP `nc -vz <api> 6443` times out; from the admin IP succeeds |
| M2 | Ansible roles `k3s_server`, `k3s_agent`, `harden` run from cloud-init, join token read from Secret Manager | Node joins with no token in user-data or Terraform outputs (grep proof) |
| M3 | Argo CD hub installed from `platform/argocd-hub`, managed by an app-of-apps `argocd-apps/mgmt` | `argocd app list` shows root and children Synced/Healthy |
| M4 | Dex federating a GitHub org; Argo CD SSO; local `admin` disabled; RBAC maps GitHub teams to Argo roles | Login as org member works; non-member denied; admin login disabled |
| M5 | External Secrets Operator reading Secret Manager | A test secret appears as a Kubernetes Secret; no key files on nodes |
| M6 | Cluster Autoscaler scales the spot MIG | Same proof as S2 on the real cluster |
| M7 | OpenCost running; labels flow into cost views | Cost for namespace `argocd` visible |
| M8 | Default-deny NetworkPolicy plus explicit allows; Pod Security `restricted` | A pod in a test namespace cannot reach another namespace; privileged pod rejected |

### DNS and TLS (Phases 1 to 3)
| ID | Requirement | Acceptance check |
|:--|:--|:--|
| D1 | Hostnames per design section 2.7 as Terraform variables; DNS records (Cloudflare) created only after Santosh approves; start DNS-only (no proxy) | `terraform plan` shows only the hostnames in design 2.7, none at the apex or existing records |
| D2 | cert-manager issues certificates (Let's Encrypt staging first, then production); HTTP-01 for single names, DNS-01 only if a wildcard is approved, via the CNAME-delegated zone | `kubectl get certificate` Ready for `argocd`, `sso`; browser shows a trusted chain |
| D3 | Standalone Dex at `sso.learnwithsk.dev`; Argo CD uses native OIDC with callback `/auth/callback`; GitHub OAuth app lists only Dex's callback | Login flow works end to end; client secrets come from External Secrets, not Git |
| D4 | No DNS credential with write access to the whole zone is stored in-cluster | Credential scope listed in PR; a Cloudflare token scoped to this zone with DNS edit only, held in the secret store; or no DNS credential at all if HTTP-01 is used |

### Phase 3: preprod (AWS)
| ID | Requirement | Acceptance check |
|:--|:--|:--|
| P1 | Permanent server EC2 plus spot ASG (mixed instances, `capacity-optimized`, min 0, max from D6); no NAT Gateway (see design section 7) | `aws ec2 describe-nat-gateways` empty for the VPC; nodes reach GHCR |
| P2 | NTH IMDS mode on spot nodes; CA with minimal IAM scoped to the ASG | IAM policy in PR has no wildcard resources beyond Describe calls CA documents |
| P3 | Hub registers preprod with a scoped ServiceAccount (option A), AppProject limiting repo and destinations | Argo cannot deploy to `kube-system` of preprod from a test app; 6443 only open to hub egress IP |
| P4 | App-of-apps `argocd-apps/preprod` and `envs/preprod` deploy `public-gists-parser` and Havcon | Both Synced/Healthy on the hub |
| P5 | Load test raises pods, then nodes, then returns to the permanent node only | Graph or log of node count over time attached |

### Phase 4 and 5
Backstage (or lighter alternative per D4) behind the same Dex; per-pod cloud identity via self-hosted ServiceAccount issuer; backup and restore rehearsal; argocd-agent evaluation. Acceptance checks to be written when D4 and the spike results are in.

## Values Codex needs from the owner (do not guess; ask in the PR)

| Value | Status |
|:--|:--|
| GitHub organization | **Chosen: `havcon-io`** (owner shared its URL 2026-12-12, so it appears to exist; I could not open it from this session to confirm). Teams to map to Argo roles: proposed `platform-admins` and `viewers`, to be confirmed |
| GCP project ID and billing account; AWS account ID | Needed (D1, D2) |
| AWS region | **Decided: `ap-south-2` (Hyderabad)**. Terraform variable default; all AWS resources and state live there |
| GCP region | **Decided: `us-central1` (Iowa)**. Price and Spot checks still to run in Phase 0 (U9, O3) |
| DNS host for `learnwithsk.dev` | **Answered: Cloudflare.** Still needed: a zone-scoped Cloudflare API token (DNS edit, this zone only), created by the owner, never in Git |
| Currency of credits (assumed USD) and credit type on GCP (free trial or other) | Needed (D6, section 7.1) |
| Admin source IP for the API firewall rule | Needed |
| Decision D10 (tear down or pay at credit expiry) | Needed before day 75 |

Budget inputs from the owner: GCP about $100/month for 90 days, AWS about $50/month for 4 months, both from credits granted 2026-12-11. All alert thresholds and caps derive from these (design section 7.1).

## Prerequisites for the owner (before any AWS work)

1. **Enable the Hyderabad region** (`ap-south-2` is opt-in and off by default) in the new AWS account: Billing and Account settings, AWS Regions, Enable. Enabling takes a while to complete; confirm the status shows enabled before Phase 0. Verify the exact console path in the AWS Account Management docs, which I have not read.
2. Create IAM/OIDC trust for GitHub in that account (Phase 1) only after the region is enabled; IAM is global, but regional service endpoints for `ap-south-2` are not usable until enablement finishes.
3. Confirm the Phase 0 instance types exist in Hyderabad (`aws ec2 describe-instance-type-offerings --region ap-south-2`): t4g.small, t4g.medium, m6g.large, t3.medium.

## Open questions and unknowns (flag, do not guess)

| # | Unknown | Resolve by |
|:--|:--|:--|
| U1 | GCE provider ID format and CA behaviour on self-managed K3s | S3 |
| U2 | Whether K3s sets `k3s://` provider IDs over a kubelet-supplied value | S1 |
| U3 | GCP graceful shutdown behaviour on Spot preemption with kubelet config | S5 |
| U4 | Backstage OIDC config keys against Dex (page body was not read) | Read `backstage.io/docs/auth/oidc` before Phase 4 |
| U5 | OpenCost on self-managed K3s with cloud pricing integration | Phase 2 M7 |
| U6 | K3s network policy controller present and enforcing on chosen version | M8 |
| O2 | GitHub organization name and team names | **Answered in part**: org `havcon-io` (created by owner, not independently verified); team names proposed, not confirmed |
| O3 | Can a GCP free-trial account run Spot VMs, an external IP and the quotas this design needs | Phase 0 |
| O1 | DNS provider of `learnwithsk.dev` | **Answered: Cloudflare** (2026-12-12) |
| U8 | Federated (keyless) auth for cert-manager and ExternalDNS DNS solvers | Phase 1 spike |
| U9 | GCP per-region prices (not obtainable without an API key or the calculator, tried 2026-12-12) and Spot availability; AWS spot data is from March 2026 | Before Phase 1: refresh the advisor JSON (`spot-bid-advisor.s3.amazonaws.com/spot-advisor-data.json`, fields `spot_advisor[region][Linux][type]` with `s` savings and `r` interruption bucket) and run the GCP Pricing Calculator; record results in the PR |
| U7 | All price figures | AWS and GCP calculators, before Phase 1 sign-off |

## Runbooks to write (outline; each in `docs/runbooks/`)

1. `bootstrap-mgmt.md`: accounts, OIDC trust, state buckets, first apply, first Argo CD login.
1a. `dns-and-tls.md`: create Cloudflare records, issue certificates, rotate the GitHub OAuth app secret.
2. `bootstrap-preprod.md`: apply, register with hub, first sync.
3. `add-environment.md`: copy the pattern for QA or prod (overlay, AppProject, cluster Secret, `prod=true`).
4. `spot-interruption.md`: what each cloud does, how to read NTH/kubelet logs, what "normal" looks like.
5. `cost-review.md`: weekly check of budgets, OpenCost, node-hours; how to lower caps in an emergency.
6. `rotate-hub-credentials.md`: rotate the preprod ServiceAccount token and the Dex client secrets.
7. `backup-restore.md`: snapshot, restore drill, expected RTO.
8. `teardown.md`: destroy order, what is retained, how to verify nothing is billing.
9. `troubleshooting.md`: node not joining, CA not scaling (provider ID), SSO login loops.

## Definition of done for the whole programme
- All Phase 2 and 3 checks pass and evidence is attached to the PRs.
- No long-lived cloud key exists in Git, CI secrets or on nodes (searched and stated in the final PR).
- A cost report shows actual spend within the D6 ceiling for one full week.
- Runbooks 1 to 9 exist and the teardown runbook was executed once against a scratch copy.
