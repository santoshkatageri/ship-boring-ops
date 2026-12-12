# Design: GCP management cluster and AWS preprod cluster (K3s on spot)

Status: **proposal, nothing built or applied.** No cloud resources exist for this design.
Date: 2026-12-12. Author: Claude, for Santosh Katageri.

Tags used below: **[verified]** = checked against a primary doc (linked). **[spike]** = I believe it works
but it must be proven on a throwaway cluster before we commit. **[estimate]** = my number, not checked
against a price list.

## 1. What we are building

| Cluster | Cloud | Role | Shape |
|:--|:--|:--|:--|
| `mgmt` | GCP | Argo CD hub for every environment, plus the IDP (Backstage by default), one OIDC issuer | 1 permanent node (K3s server) + autoscaled spot workers |
| `preprod` | AWS | Pre-production, same shape as prod. QA is skipped for now | 1 permanent node (K3s server) + autoscaled spot workers |
| `local-dev` | kind | Unchanged. Keeps its own Argo CD | n/a |

Both clouds use the same pattern: one always-on server node holds the control plane and anything that
must not be interrupted. Workers come from a spot-priced instance group that grows when pods cannot be
scheduled and shrinks (to zero where useful) when they can.

### Goals
- Hub-and-spoke GitOps: one Argo CD in `mgmt` deploys to `preprod` (and later prod) from this repo.
- One identity provider for humans (Argo CD, Backstage) and no long-lived cloud keys anywhere.
- Hard and soft cost limits, visible cost per environment.
- Shared Ansible roles across providers, Terraform per cloud (earlier decisions).

### Non-goals
- High availability of the control plane. A single server node is a deliberate cost trade, see section 9.
- QA environment, prod, prod-dr (later; the pattern is meant to repeat).
- Replacing the local kind workflow.

### Anti-goals (would make this a failure even if it technically works)
- A hub credential that lets one compromised pod take over every cluster.
- A bill that can run away because a spot pool scales on a bad signal.
- A design that only works because we assumed a managed-Kubernetes feature (GKE or EKS) that K3s lacks.

## 2. Decisions in this doc, with the alternatives

### 2.1 How worker nodes autoscale

Candidates:

| Option | Verdict |
|:--|:--|
| **Cluster Autoscaler (CA) with an AWS ASG / GCE MIG** | **Recommended.** CA lists `aws` and `gce` as `--cloud-provider` values [verified: [CA FAQ](https://raw.githubusercontent.com/kubernetes/autoscaler/master/cluster-autoscaler/FAQ.md)]. It scales up when the scheduler marks pods unschedulable and supports scale from zero [verified, same page]. |
| Karpenter | Not chosen. I did not verify any non-EKS support, and I will not assume it. Revisit only with a primary doc that says it works on self-managed clusters. |
| Cluster API / Rancher provider for CA | Not chosen. `clusterapi` and `rancher` exist as CA providers [verified, same FAQ] but add a management layer we do not need for two clusters. |
| Custom scripts | Rejected. We would rebuild CA badly. |

**The catch (largest technical risk):** CA matches Kubernetes nodes to ASG instances by `providerID`.
On AWS the kubelet must carry `aws:///<az>/<instance-id>` [verified: [CA AWS README](https://github.com/kubernetes/autoscaler/blob/master/cluster-autoscaler/cloudprovider/aws/README.md)].
K3s' built-in cloud controller sets `k3s://` instead, which CA cannot use [verified: [k3s #1644](https://github.com/k3s-io/k3s/issues/1644)].
The maintainers' recommended path is to disable the built-in controller (`--disable-cloud-controller` on every server)
and run the cloud's own controller [verified, same issue]. K3s warns that doing this removes the
ServiceLB-hosting CCM, leaves node provider IDs unset, and that `cloud-provider=external` without a working CCM
leaves nodes tainted and unschedulable [verified: [k3s networking docs](https://docs.k3s.io/networking/networking-services)].

Plan: server started with `--disable-cloud-controller`; install the out-of-tree cloud provider (AWS CCM / GCP CCM)
or set the kubelet `provider-id` at join time from instance metadata; replace ServiceLB with an ingress that
does not need it. For GCP the equivalent provider ID format and CA behaviour on self-managed GCE are
**[spike]**: I could not fetch the GCE provider README, so nothing about GCE is verified beyond `gce` being a
supported provider. **Phase 0 exists to prove this on both clouds before anything else.**

### 2.2 How "autoscale on traffic" actually works
CA reacts to pending pods, not to traffic. The chain is:
traffic, then a pod autoscaler (HPA on CPU or requests, or KEDA on a Prometheus/HTTP metric), then new pods go
Pending, then CA adds a spot node. Expect 1 to 3 minutes from traffic spike to a ready node, so keep the permanent
node sized to absorb a spike while the pool grows. KEDA adds a component; start with HPA and add KEDA only if CPU
is a poor signal [my call].

### 2.3 Spot interruption handling
- **AWS:** two-minute interruption notice via instance metadata `/latest/meta-data/spot/instance-action`
  [verified: [EC2 docs](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/spot-instance-termination-notices.html)].
  Run AWS Node Termination Handler in **IMDS mode** (DaemonSet) on spot nodes. It works on any cluster on AWS,
  including self-managed, handles spot interruption and rebalance events, and by default only cordons on
  rebalance [verified: [NTH README](https://github.com/aws/aws-node-termination-handler)]. Queue mode needs SQS,
  EventBridge and lifecycle hooks; not worth it at this size. Use ASG mixed instances with the
  `capacity-optimized` strategy and same-size instance types, as CA's README advises [verified, CA AWS README].
  Suspend or tolerate ASG AZ-rebalance [verified, same README].
- **GCP:** Spot VMs get a `preempted` metadata flag; notice is 0s by default or 120s if configured at creation,
  followed by a best-effort 30s ACPI shutdown. They have no max runtime unless set and no SLA
  [verified: [Spot VM docs](https://docs.cloud.google.com/compute/docs/instances/spot)]. Set the 120s notice.
  GCP has no NTH equivalent that I verified. Plan: kubelet graceful node shutdown so pods get drained on the ACPI
  signal **[spike]**, plus PodDisruptionBudgets.
- Both: workloads on spot need `replicas >= 2`, a PDB, topology spread across node types, and graceful shutdown handling.

### 2.4 What runs where

| Permanent node (taint-free, default) | Spot pool (label `capacity=spot`, taint `spot=true:NoSchedule`) |
|:--|:--|
| K3s server, CoreDNS, CA, cloud controller, ingress | Stateless apps with replicas >= 2 |
| Argo CD application-controller and repo-server (mgmt) | Argo CD UI/server replicas, if memory allows |
| Dex/IdP, Postgres (Backstage), External Secrets | Backstage backend replicas beyond the first |
| Anything with a PVC | Batch, Havcon test workloads, OpenCost exporters |

Rule: no PVC and no single-replica critical component on spot. Apps opt in with a toleration, so nothing lands on
spot by accident. On AWS, CA needs ASG tags for scale-from-zero labels and taints, and the labels and taints must
also be applied by kubelet config at join; CA does not set them [verified, CA AWS README].

### 2.5 One IdP for people

| Option | Cost | Trade |
|:--|:--|:--|
| **Dex federating GitHub** (recommended to start) | $0, already bundled with Argo CD | Argo CD docs say to use Dex when you want connector features such as mapping GitHub org/team membership to groups; Dex default storage is in-memory and unsafe with multiple replicas, and Dex logins don't refresh tokens [verified: [Argo CD user management](https://argo-cd.readthedocs.io/en/stable/operator-manual/user-management/)]. Needs a GitHub **organization** (teams give groups); the owner is creating a free one named `havcon-io` (O2). Backstage then uses its OIDC provider against Dex ([Backstage OIDC docs](https://backstage.io/docs/auth/oidc), listed in search results; page body not read, so config keys are **[spike]**). |
| Keycloak / Authentik / Zitadel self-hosted | $0 licence, 1 to 2 GB RAM, more ops | Real user management, MFA policy, but one more stateful service on a small cluster. |
| Managed (Google Workspace, Entra, Okta, Auth0) | Varies | Least ops; needs an account we do not know you have. |

Argo CD itself recommends native OIDC when you already run an OIDC provider and Dex when you need connectors
[verified, same page]. Start with Dex+GitHub; move to Keycloak/Zitadel only if you need non-GitHub users or MFA policy.
Stable redirect URLs and TLS use `learnwithsk.dev` (section 2.7).

### 2.7 Domain and hostnames (`learnwithsk.dev`)

Yes, the domain is needed and removes decision D5. Proposed names (a proposal; nothing is registered or changed):

| Hostname | Cluster | Purpose |
|:--|:--|:--|
| `argocd.learnwithsk.dev` | mgmt | Argo CD UI/API; `argocd-cm` `url` set to this base URL |
| `sso.learnwithsk.dev` | mgmt | Dex, the single OIDC issuer |
| `portal.learnwithsk.dev` | mgmt | Backstage, phase 4 |
| `*.preprod.learnwithsk.dev` (for example `gists.preprod.learnwithsk.dev`) | preprod | Preprod apps |
| `api.mgmt.learnwithsk.dev`, `api.preprod.learnwithsk.dev` | each | Kubernetes API, firewalled per section 5; only if a name is wanted over a raw IP |

Consequences:
- **One issuer for both tools:** Argo CD's bundled Dex only serves Argo CD, and its GitHub callback is `https://argocd.learnwithsk.dev/api/dex/callback`. To share one IdP with Backstage, run a standalone Dex at `sso.learnwithsk.dev` and configure Argo CD with native OIDC, whose callback is `https://argocd.learnwithsk.dev/auth/callback` [verified: [Argo CD user management](https://argo-cd.readthedocs.io/en/stable/operator-manual/user-management/)]. Backstage gets its own client and callback on `portal.learnwithsk.dev` **[spike: exact path from Backstage OIDC docs]**. The GitHub OAuth app registers only Dex's callback.
- **TLS:** cert-manager. Prefer HTTP-01 on the ingress for single names. DNS-01 is needed only for wildcards such as `*.preprod.learnwithsk.dev`. cert-manager supports Route53, Google Cloud DNS and Cloudflare for DNS-01, but its documented examples authenticate with stored keys, and its page does not describe workload identity [verified: [cert-manager DNS01](https://cert-manager.io/docs/configuration/acme/dns01/)]. That conflicts with "no long-lived keys". Two ways out: delegate `_acme-challenge` by CNAME to a small dedicated zone with a narrowly scoped credential (supported, `cnameStrategy: Follow`, same page), or avoid wildcards. Whether Cloud DNS or Route53 solvers can use federated credentials is **[spike]**.
- **ExternalDNS** can create DNS records from Ingress objects on Google Cloud DNS, Route53 and Cloudflare, tracks ownership with TXT records (`--txt-owner-id`, unique and stable per cluster) and can be limited with `--domain-filter` [verified: [ExternalDNS docs](https://kubernetes-sigs.github.io/external-dns/latest/)]. It also needs DNS credentials, so it carries the same key question. With only a handful of hostnames, static records created once by Terraform are simpler and safer; add ExternalDNS only if hostnames start changing often (my recommendation).
- **DNS host: Cloudflare (owner, 2026-12-12).** Cloudflare is supported by both cert-manager (DNS-01) and ExternalDNS [verified in the pages cited above]. Keep DNS in Cloudflare; do not delegate to Cloud DNS or Route53 (one fewer moving part). Records are created either by hand once, by Terraform's Cloudflare provider, or by ExternalDNS; I have not read the Cloudflare provider docs, so provider details are **[spike]**. The no-long-lived-keys rule cannot be met for Cloudflare, since its API uses tokens: instead use a Cloudflare API token scoped to this one zone with DNS edit only, stored in Secret Manager / SSM and delivered by External Secrets, rotated per `rotate-hub-credentials.md`. If wildcards are avoided (HTTP-01 for single names), cert-manager needs no DNS credential at all; that is the preferred route and ExternalDNS stays optional. Whether Cloudflare's proxy (orange cloud) stays off for these hostnames is **[spike]**; start with DNS-only records so TLS terminates in the cluster. Where the registrar is does not matter for this design.
- Do not point the apex or any other existing record at the clusters. No DNS change is made by this PR.

### 2.6 Backstage as the IDP
Backstage is a framework you build and host yourself, not a product you install; expect a custom image, a Postgres
database, and ongoing upgrades. It is the right choice if you want a software catalog and templates; it is
heavy for one person. **My recommendation: stand up the hub with Argo CD only, add Backstage as phase 4**, and if
the goal is just a service catalog, evaluate a lighter option first. You said Backstage or any suitable IDP,
so this is your call (decision D4).

### 2.8 Region selection

Goal: low cost, high spot availability, reasonable latency from India, workable cross-cloud traffic. Method and sources:
- AWS on-demand prices: AWS bulk price list (`pricing.us-east-1.amazonaws.com/offers/v1.0/aws/AmazonEC2/current/<region>/index.csv`), rows effective 2026-12-01, Linux, shared tenancy, fetched 2026-12-12.
- AWS spot: the data behind the [Spot Instance Advisor](https://aws.amazon.com/ec2/spot/instance-advisor/) (`spot-bid-advisor.s3.amazonaws.com/spot-advisor-data.json`), fetched 2026-12-12 but **last modified 2026-03-20, so it is about nine months old**. It gives average savings versus on-demand and an interruption-frequency bucket (r0 <5%, r1 5-10%, r2 10-15%, r3 15-20%, r4 >20% per month). Spot $/h below is my arithmetic (on-demand x (1 - savings)); real spot prices move.
- GCP: **no per-region price could be obtained from a primary source, so GCP numbers are missing, not estimated.** Tried on 2026-12-12: (1) the Cloud Billing Catalog API (`cloudbilling.googleapis.com/v1/services/...`) answers 403 `PERMISSION_DENIED` to an anonymous call, so it needs an API key or credentials, which this session does not have; (2) Google's pricing pages (`cloud.google.com/products/compute/pricing/general-purpose`, `cloud.google.com/spot-vms/pricing`, `cloud.google.com/compute/all-pricing`) are rendered per region by a selector, and the text I could fetch had one unlabelled price set (e2-standard-2 $0.06701142/h) with no region named, no e2-small/e2-medium rows and no Spot rows, so I did not use it; (3) the calculator's `pricelist.json` on `cloud.google.com` returns an HTML page, and the `appspot.com` copy is blocked by this session's network policy; (4) no open dataset was tried, since an unofficial copy would not be a primary source.

AWS candidates (instance types the design uses; USD per hour unless noted):

| Region | t4g.small on-demand | t4g.medium on-demand | gp3 $/GB-month | t4g.medium spot saving / interrupts | m6g.large spot saving / interrupts | t3.medium spot saving / interrupts |
|:--|--:|--:|--:|:--|:--|:--|
| ap-south-1 Mumbai | 0.0112 | 0.0224 | 0.0912 | 60% / r4 | 47% / r4 | 58% / r2 |
| **ap-south-2 Hyderabad** (opt-in) | 0.0112 | 0.0224 | 0.0912 | 56% / **r0** | 66% / **r1** | 67% / **r0** |
| ap-southeast-1 Singapore | 0.0212 | 0.0424 | 0.0960 | 56% / r4 | 54% / r4 | 59% / r2 |
| us-east-1 N. Virginia | 0.0168 | 0.0336 | 0.0800 | 49% / r3 | 57% / r4 | 60% / r4 |
| us-east-2 Ohio | 0.0168 | 0.0336 | 0.0800 | 55% / r4 | 67% / r4 | 69% / r1 |
| us-west-2 Oregon | 0.0168 | 0.0336 | 0.0800 | 55% / r3 | 65% / r4 | 57% / r1 |
| eu-north-1 Stockholm | 0.0172 | 0.0344 | 0.0836 | 44% / r4 | 66% / r1 | 63% / r1 |

Findings:
- The two India regions are the cheapest of those checked, about a third cheaper than US regions for these types (t4g.medium 0.0224 vs 0.0336 per hour), and they are the closest to you. Singapore is about twice the price.
- On spot availability, Hyderabad has the lowest interruption buckets (r0 to r1 on most types shown), Mumbai is mostly r4 for t4g.medium and m6g.large. Hyderabad is an **opt-in region**, off by default until you enable it in the account [verified: [Control Tower opt-in regions](https://docs.aws.amazon.com/controltower/latest/userguide/opt-in-region-considerations.html)]. Possible downsides I have not checked: fewer instance types, fewer AZs, some services launching later.
- Spot data is stale (March 2026): re-run the query before Phase 1 (method in the spec). Use two or three instance types in the ASG, not one, as the CA README advises.
- Public IPv4 is $0.005 per in-use address-hour (about $3.65/month), checked for us-east-1 only in the VPC price list published 2026-12-10; I assume it is flat across regions.

**AWS: `ap-south-2` (Hyderabad), chosen by the owner on 2026-12-12; runner-up `ap-south-1` (Mumbai).** Same price, better interruption rates on the advisor data, both in India. If opting in the region causes friction or a needed service is missing, use Mumbai with t4g.small / t3.medium workers (r1 to r2 there), not t4g.medium.

**GCP: `us-central1` (Iowa), chosen by the owner on 2026-12-12.** I could not verify GCP regional prices or Spot availability (attempts listed above), so this is the owner's call, not a data-backed recommendation. Consequences:
- **Latency:** you reach Argo CD and the IDP from India, so page loads and CLI calls are slower than from an Indian region. I did not measure it. The hub itself is not latency sensitive.
- **Cross-cloud traffic** now crosses continents (Iowa to Hyderabad). It is still small (manifests and watch events; images come from GHCR), but the API watch connection is long-lived, so expect more latency on sync status and tolerate timeouts in Argo CD settings **[spike]**. Re-check egress cost per GB on both sides once real traffic is measured (rates not checked).
- **Cost estimate:** the section 7 GCP figure (about $70/month) came from my memory of US prices, which is the right region family. The only Google page text I could read showed e2-standard-2 at $0.06701142 per hour with no region named, about $49/month, matching my $49 line, but I cannot attribute it to a region. Treat the estimate as unchanged and unverified; run the calculator for `us-central1` before Phase 1 (U9).
- **Spot:** capacity in a large US region is often assumed to be better, but I have no source for that and Google publishes no availability data; the Phase 0 spike must test Spot creation and preemption there.
- GCP trial credits apply to the project, not to a region; I have not checked any region restriction on trial accounts (O3).

Other criteria:
- **Latency from India:** Indian regions give the lowest latency for you to the Argo CD UI and APIs. The hub-to-spoke path only carries Kubernetes watch traffic and is latency tolerant, so putting the two clusters in different Indian metros is fine. I did not measure latency.
- **Cross-cloud egress:** Argo CD sync traffic between hub and spoke is small (manifests and watch events); images come from GHCR, not across clouds. I did not check either cloud's per-GB egress rate; at under about 10 GB/month any plausible rate is a dollar or so. Put it in the cost review runbook and watch it.
- **Data residency:** both clusters hold no personal data beyond GitHub identities in Argo/Dex logs and the audit trail; India regions keep that in India. This is not legal advice.
- **Spot capacity resilience:** use at least three instance types (two on AWS if Hyderabad types are few) and allow the ASG/MIG to span all AZs in the region.

## 3. Reference architecture

```
GitHub (ship-boring-ops, app repos)
   | OIDC tokens (CI -> clouds, no keys)          | git pull
   v                                               v
+--------------- GCP: mgmt (k3s) ----------------+        +------------ AWS: preprod (k3s) -----------+
| permanent node: server, Argo CD, Dex, Postgres  |  6443  | permanent node: server, CA, NTH, ingress  |
| spot MIG (0..N): Backstage, extras              +------->| spot ASG (0..N): preprod workloads        |
+-------------------------------------------------+ hub    +-------------------------------------------+
        ^ OpenCost, budgets, labels                 cred          ^ OpenCost, budgets, tags
```

Repo layout (extends what exists; not created yet):
```
terraform/modules/gcp-k3s/        # VPC, firewall, MIG(spot), permanent VM, service accounts
terraform/modules/aws-k3s/        # evolves modules/aws-ec2: ASG(spot), permanent EC2, IAM
terraform/environments/{gcp-mgmt,aws-preprod}/
ansible/roles/{k3s_server,k3s_agent,harden}/   # shared by both clouds, run from cloud-init
platform/{argocd-hub,dex,backstage,opencost,external-secrets,cluster-autoscaler}/
argocd-apps/{mgmt,preprod}/       # app-of-apps per cluster, same pattern as local-dev
envs/preprod/                     # overlays; prod overlays will set HAVCON prod=true
```
Existing `terraform/modules/aws-ec2` has a NAT gateway and bastion; I will not reuse the NAT gateway (see section 7).

## 4. Hub to preprod access and blast radius

Argo CD needs credentials for each remote cluster. Options:

| Option | Credential on hub | Notes |
|:--|:--|:--|
| **A. Cluster Secret with a ServiceAccount token** (recommended now) | Yes: one token per cluster, held in the `argocd` namespace | Standard and simple. Limit damage: use a ClusterRole scoped to what Argo manages, not `cluster-admin`; restrict AppProjects by destination and source repo; restrict API port 6443 on preprod to the hub's static egress IP; keep the Secret in an external secret store. A hub compromise still equals preprod compromise, so prod gets option B or C. |
| B. argocd-agent (agents dial out to the hub) | None on hub | Hub-and-spoke, mTLS, no inbound connections to spokes. But it is pre-1.0 (v0.11.0 on pkg.go.dev; page says "Stable version" unchecked) [verified: [pkg.go.dev](https://pkg.go.dev/github.com/argoproj-labs/argocd-agent)]. Use as an opt-in spike, not for the first cut. |
| C. One Argo CD per cluster, hub only for visibility | None | Best isolation; contradicts "hub controls all environments". |

Recommendation: A for preprod, with B evaluated before any prod cluster joins the hub.

## 5. Security

- **API endpoint:** both servers expose 6443 only to the hub egress IP and a named admin IP (cloud firewall / security group). No public SSH; use SSM Session Manager (AWS) and IAP/OS Login (GCP) **[spike on exact IAP setup]**.
- **No long-lived keys.**
  - CI to cloud: GitHub Actions OIDC. Cloud trusts the token's claims (`sub` such as `repo:owner/repo:environment:prod`, plus `repository`, `ref`) [verified: [GitHub OIDC concepts](https://docs.github.com/en/actions/concepts/security/openid-connect)]. AWS: IAM OIDC provider + role per environment. GCP: Workload Identity Federation pool + provider. Pin trust to repo and environment, not just org.
  - Terraform state: S3 / GCS buckets with versioning; separate state per cluster.
  - In-cluster cloud access (CA, NTH, External Secrets, OpenCost): phase 1 uses the permanent node's instance profile / service account, with the cloud-calling pods pinned to that node and metadata hop limit 1 on spot nodes so ordinary pods cannot reach it **[spike]**. Phase 2: self-hosted ServiceAccount issuer (K3s `service-account-issuer` apiserver arg, JWKS published to a bucket) so pods federate through AWS IAM OIDC / GCP WIF with per-pod roles **[spike]**. EKS Pod Identity and GKE Workload Identity are managed-service features and do not apply.
- **Join token:** the K3s agent token lives in Secret Manager / SSM Parameter Store; spot nodes fetch it with their instance role at boot. Never in user-data in plain text.
- **Secrets in the cluster:** External Secrets Operator backed by Secret Manager / SSM Parameter Store. SOPS with a cloud KMS key is the fallback if we want secrets in Git. Either way, nothing secret in this public repo.
- **Cluster hardening:** reuse `ansible/playbooks/harden-k3s.yml`; K3s secrets encryption at rest; Pod Security Standard `restricted` (already used in `envs/*`); default-deny NetworkPolicies per namespace, with explicit allows for ingress, DNS and Argo. K3s ships a network policy controller by default **[spike: confirm on the chosen K3s version]**.
- **Argo CD:** SSO only, `admin` account disabled after first login, RBAC from Dex group claims (`groups` scope) [verified, Argo CD user management page]. Group changes apply at next login [verified, same page].
- **Supply chain:** Image Updater write-back keeps using the deploy-key pattern already in `runbooks/local-dev/03-write-back-deploy-key.md`; pin Argo CD and chart versions.

## 6. Cost controls

Budgets alert; they do not stop spend. The hard stops are structural:

| Layer | Control |
|:--|:--|
| Node count | ASG `max_size` and MIG `max_replicas` per pool; CA `--max-nodes-total` |
| Instance cost | Instance types fixed to a short allow-list; spot only in the worker pool |
| Quota | GCP Compute CPU quotas and AWS Service Quotas lowered to what we need |
| Namespace | `ResourceQuota` and `LimitRange` per namespace |
| Alerts | AWS Budgets plus Cost Anomaly Detection; GCP Billing budgets to email/Pub-Sub. Thresholds at 50/80/100% of the ceiling (D6) |
| Attribution | Tags/labels on every resource: `project=havcon`, `env`, `owner`, `managed-by=terraform` |
| Visibility | OpenCost in each cluster. Cloud pricing integration on self-managed clusters needs config **[spike]**; fall back to custom pricing |
| Idle | Spot pools scale to zero when nothing is pending (CA scale-from-zero, [verified](https://raw.githubusercontent.com/kubernetes/autoscaler/master/cluster-autoscaler/FAQ.md)). Optional: stop the preprod permanent node outside working hours (saves ~60%, but preprod is down; decision D8) |
| Hub guardrail | Havcon itself rightsizes requests; hub apps carry requests so CA decisions are honest |

## 7. Cost estimate

**[estimate]**: on-demand list prices from memory, 730 h/month, US regions, spot discounts taken
conservatively. Verify with the AWS and GCP calculators before committing; do not treat as a quote.

**GCP mgmt**

| Item | Assumption | $/month |
|:--|:--|--:|
| Permanent node | e2-standard-2 (2 vCPU, 8 GB), on-demand | ~49 |
| Spot workers | avg 0.5 node of the same type at ~65% discount | ~9 |
| Disk | 60 GB pd-balanced across nodes | ~6 |
| Static external IP | 1, in use | ~4 |
| Secret Manager, logging, misc | low volume | ~3 |
| Load balancer | none: ingress on the permanent node's IP | 0 |
| **Total** | | **~70 (range 60 to 100)** |

**AWS preprod**

| Item | Assumption | $/month |
|:--|:--|--:|
| Permanent node | t4g.medium (2 vCPU, 4 GB) | ~25 |
| Spot workers | avg 1 node of t4g.medium or m6g.large-class mix | ~10 |
| EBS | 60 GB gp3 | ~5 |
| Public IPv4 | ~2 in use at ~$3.65 each | ~7 |
| NAT | NAT Gateway ~$33/month plus data: **not used**; nodes in a public subnet with locked-down security groups, or a small NAT instance (~$4) | 0 to 4 |
| SSM/Secrets/Budgets | low volume | ~2 |
| **Total** | | **~50 (range 40 to 80)** |

Combined roughly **$120/month (range $100 to $180)**. The largest levers: skipping Backstage until needed, stopping
preprod off-hours, and spot sizing. The biggest hidden cost risk is data egress between GCP and AWS for Argo sync and
image pulls; keep images in GHCR and the repo on GitHub so hub-to-spoke traffic is small.

### 7.1 Fit against your credits

You gave: **AWS 200 credits valid 4 months, GCP 300 credits valid 90 days, granted 2026-12-11.** I assume USD; please confirm.
That is about **$50/month on AWS** and **$100/month on GCP**.

| Cloud | Ceiling | Estimate | Fit |
|:--|--:|--:|:--|
| GCP mgmt | ~100 | ~70 (60 to 100) | Fits, about $90 of slack over 90 days |
| AWS preprod | ~50 | ~50 (40 to 80) | **Tight: no headroom, could exceed.** Use the trimmed variant |

**Trimmed AWS variant [estimate]:** permanent node t4g.small (2 GB) instead of t4g.medium (about $12 vs $25), spot pool kept at
minimum 0 and capped at 2 nodes (average 0.3 node, about $3), 30 GB gp3 (about $2.5), one public IPv4 only (about $4),
no NAT, no Backstage on preprod. Total about **$25 to $30**, leaving room for traffic tests. Risk: 2 GB is enough for a
K3s server plus Cluster Autoscaler, NTH and ingress, but it must be proven in Phase 0 **[spike]**. If it does not fit,
fall back to t4g.medium and stop the permanent node off-hours (decision D8), which also lands near $30 to $35.
GCP needs no trim, but the same 0 to 2 spot cap applies.

**Correction after region research (2.8).** The AWS figures above came from my memory of US prices. In `ap-south-2` or `ap-south-1` the checked on-demand rates (2026-12-01) give about: t4g.medium permanent $16.4/month (0.0224 x 730), spot worker average 0.3 node at about $2, 40 GB gp3 about $3.6, one or two public IPv4 about $3.7 to $7.3, misc about $2. That is roughly **$28 to $31/month, which fits the $50 ceiling without the t4g.small trim**; keep the trim as a fallback only. The GCP estimate is still unchecked per region.

**What credits do and do not cover.** Verify again at signup; these are the only facts I checked:
- AWS promotional credits are not applied to AWS Marketplace, Route 53 domain registration or transfer, support plans, or **upfront fees for Savings Plans and Reserved Instances** [verified: [AWS credit terms](https://aws.amazon.com/awscredits/)]. So: no upfront commitments, and no paid support plan, during the credit period. Credit that is redeemed stops at the expiry date; unused credit is forfeited and not refunded [verified, same page]. Whether Route 53 hosted zones, Cost Anomaly Detection or Budgets are charged or covered is not stated there; they are small and I have not assumed either way.
- If the GCP 300 is the standard free trial ("$300 for 90 days"): when it ends by spend or by date, workloads are shut down; you can upgrade within 30 days to recover resources and data; otherwise workloads are deleted and you are not charged; nothing is charged unless you manually upgrade [verified: [Google Cloud Free Trial FAQs](https://cloud.google.com/signup-faqs?hl=en)]. The page does not list which products are excluded and does not mention Spot VMs, external IPs or quota limits on trial accounts, so **whether a trial account can run this design is a Phase 0 check [spike]**, along with whether it is a trial or another credit type.

**When credits run out (decision D10).**
- *Recommendation: tear down by default; pay only if you choose to.* Everything is in Git and Terraform, so a rebuild is one apply plus the bootstrap runbook. Keep the stop date visible: calendar reminders at 30 and 14 days before expiry on each cloud, and a `teardown.md` runbook (section 8).
- **GCP is the cliff.** The hub lives there, and a trial account is shut down at expiry and deleted after the 30-day grace unless upgraded [verified]. The hub is the part that must survive. Choices at day 75: upgrade GCP to a paid account (the design costs about $70/month there), or move the hub to AWS while AWS credits last, or rebuild it elsewhere.
- **Do not keep Terraform state or backups only in the GCP trial project.** Put state and backups where they outlive it (the AWS account while it has credits, or a bucket you keep paying for). Otherwise the deletion takes the way to rebuild with it.
- **AWS:** at expiry the account bills normally (I infer this from the credit terms; I did not find an explicit statement). Tear down or accept about $30 to $50/month.

**Guardrails sized to the ceilings** (budgets only alert; the caps are the hard stop):
- Budget alerts: GCP at 50, 70, 90 (of 100) and a forecast alert; AWS at 25, 35, 45 (of 50) and a forecast alert. All set below the ceiling so you hear before it is reached.
- Hard stops: spot pool max 2 nodes per cloud; CA `--max-nodes-total` 3; CPU quotas lowered to match; no load balancers, no NAT Gateway, no managed databases.
- A weekly check of remaining credit balance on both consoles (`cost-review.md`); I did not verify that either budget tool tracks credit balance.

## 8. Rollout plan (each phase is its own PR, each gated on your approval)

0. **Spike (throwaway, a few dollars, destroyed after).** Prove: K3s server with `--disable-cloud-controller` plus cloud CCM or kubelet `provider-id`; CA scales a spot ASG/MIG from 0 and back; NTH (AWS) and graceful shutdown (GCP) drain on interruption; metadata hop-limit blocks pods. Exit: written result per cloud. If GCE self-managed CA does not work, fall back to a small scheduled-scaling script or accept Spot VMs without CA on GCP.
1. **Foundations.** Terraform state buckets, OIDC trust for GitHub, budgets and quotas, tags, DNS zone.
2. **mgmt cluster.** Terraform + Ansible roles; Argo CD hub; Dex + GitHub; External Secrets; OpenCost.
3. **preprod cluster.** Same modules on AWS; register with hub (option A); app-of-apps `argocd-apps/preprod`; promote `public-gists-parser` and Havcon through `envs/preprod`.
4. **IDP.** Backstage (or lighter) on `mgmt`, same IdP.
5. **Hardening.** Per-pod cloud identity, NetworkPolicies, etcd snapshots / backup test, argocd-agent evaluation.

## 9. Risks and honest limits

- Single server node per cluster is a single point of failure. Loss of `mgmt` stops syncing but does not take down running workloads. Backups: K3s can snapshot to S3-compatible storage; GCS needs interoperability keys, which conflicts with "no long-lived keys", so GCS backup method is **[spike]** (Velero or cloud disk snapshots are the alternatives). Restore must be rehearsed in phase 5.
- Disabling the K3s cloud controller breaks the bundled ServiceLB; ingress must be provided another way.
- Spot capacity can vanish in a whole zone; the permanent node must be able to run the minimum useful set alone.
- Provider-ID handling is the hardest and least documented part; the phase 0 spike is the control for that risk.
- Pricing is an estimate until checked.

## 10. Decisions needed from you

| # | Decision | My recommendation |
|:--|:--|:--|
| D1 | GCP project and billing account (new project just for `mgmt`) | New dedicated project |
| D2 | AWS account (new, ideally under AWS Organizations) | New dedicated account for preprod |
| D3 | Regions (section 2.8) | **Decided by owner 2026-12-12: AWS `ap-south-2` Hyderabad** (opt-in; owner must enable it, see spec prerequisites) and **GCP `us-central1` Iowa** |
| D4 | IdP and IDP: Dex+GitHub now, Backstage later or now? | Dex + GitHub org, Backstage in phase 4 |
| D5 | Domain `learnwithsk.dev`, DNS hosted at Cloudflare (both answered). Remaining: a zone-scoped Cloudflare API token, created by the owner when needed | Scope: DNS edit on this one zone only; never a global API key |
| D6 | Monthly ceilings (answered): about $100 GCP, about $50 AWS, from your credits. Confirm currency is USD | Use them; AWS uses the trimmed variant (section 7.1) |
| D10 | What happens when credits expire: tear down, or pay | Tear down by default; decide before day 75 for GCP whether the hub moves or the account is upgraded |
| D7 | Hub to preprod credential model | Option A now, evaluate argocd-agent before prod |
| D8 | Allow stopping the preprod permanent node off-hours | Yes, if preprod is not used overnight |
| D9 | OK to run the phase 0 spike (small, short-lived spend) once accounts exist | Yes |
