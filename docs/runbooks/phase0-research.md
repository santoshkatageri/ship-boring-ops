# Phase 0 research and unresolved assumptions

Checked 2026-12-12. Documentation findings are not cloud acceptance results.
Source code references use the upstream revision actually inspected,
`a79fdcf38d45b92e124357730b412355847b1cc8`. It is a research revision, not a
deployment release pin. The original research below predates release selection; the AWS preparation
update at the end records pins selected on 2026-12-12. Live verification remains open.

| ID | Finding | Remaining proof / blocker |
|:--|:--|:--|
| U1 | GCE's `GceRefFromProviderId` parses `gce://<project-id>/<zone>/<instance-name>`. Its template builder reads labels and taints from `kube-env` / `AUTOSCALER_ENV_VARS`; ordinary VM resource labels alone do not establish the scale-from-zero node template. | S3 on self-managed K3s, using release-matched source and a reviewed MIG template. No GKE CCM or GKE identity assumption. |
| U2 | K3s documents `--disable-cloud-controller`; AWS CA documents kubelet `--provider-id`. | S1/S3 must show the supplied IDs persist on **all** nodes after bootstrap/restart. |
| U3 | GCP's metadata preemption notice and the ACPI shutdown period are separate. Kubelet shutdown grace settings default to zero. | Configure/review nonzero settings within the observed shutdown window, then prove S5. A 120s metadata notice alone does not invoke draining. |
| U4 | Backstage's OIDC page documents `metadataUrl`, `clientId`, `clientSecret`, `auth.session.secret` and a sign-in resolver. | Page-body verification is complete; Dex interoperability, exact callback registration and sign-in remain untested. D4 is pending; no Backstage implementation here. |
| U5 | OpenCost explicitly supports clusters on Compute Engine VMs. Its GCP pricing example requires an API key and its cloud-cost example creates a service-account key. | Those examples conflict with the key policy. Stop at keyless GCP price integration; custom pricing is documented, but neither it nor M7 is proved. Include Prometheus in later memory/disk/cost sizing. |
| U6 | K3s documents its embedded network-policy controller. | Verify enforcement on the chosen release, including the without-policy negative control and with-policy metadata denial. Document default policy scope; do not claim presence equals enforcement. |
| O3 | Current free-trial docs prohibit quota increases on non-billable trial accounts. Spot documentation distinguishes Free Tier allowances from Spot pricing. | Owner must identify the credit type and available Compute/Spot/IP quotas. No blanket claim that trial credits can/cannot run the design; actual account eligibility remains unknown. |
| O2 | `gh api orgs/havcon-io` returned `type=Organization`, `login=havcon-io`; the authenticated teams listing returned `[]`. | No teams were returned to this credential. Owner must confirm/create the intended teams; proposed names are not assumed. |
| U8 | Cloudflare uses the explicitly permitted static zone token exception; HTTP-01 requires no DNS token. | Future DNS solver/provider configuration and token permission compatibility need verification before DNS work. |
| U7/U9 | Public price/Spot refresh below. | Calculator estimate covering disks, IPs, snapshots, secrets, telemetry and cross-cloud egress still required before Phase 1. |

Primary references inspected:

- [GCE provider ID parser](https://github.com/kubernetes/autoscaler/blob/a79fdcf38d45b92e124357730b412355847b1cc8/cluster-autoscaler/cloudprovider/gce/gce_cloud_provider.go),
  [GCE template builder](https://github.com/kubernetes/autoscaler/blob/a79fdcf38d45b92e124357730b412355847b1cc8/cluster-autoscaler/cloudprovider/gce/templates.go).
  The design's GCE `README.md` URL returned no file; source was inspected instead.
- [AWS CA instructions](https://github.com/kubernetes/autoscaler/blob/a79fdcf38d45b92e124357730b412355847b1cc8/cluster-autoscaler/cloudprovider/aws/README.md)
  and [CA FAQ](https://github.com/kubernetes/autoscaler/blob/master/cluster-autoscaler/FAQ.md).
  Do not run a Compute Engine autoscaler alongside CA. The mixed-ASG candidates
  must match CPU, memory and architecture: `m6g.large` is not a same-memory
  substitute for `t4g.medium`; `t3.medium` needs a different architecture image.
  See [AWS instance specifications](https://docs.aws.amazon.com/ec2/latest/instancetypes/gp.html).
- [K3s server options](https://docs.k3s.io/cli/server),
  [networking services](https://docs.k3s.io/networking/networking-services),
  [kubelet shutdown configuration](https://kubernetes.io/docs/concepts/cluster-administration/node-shutdown/),
  [GCP Spot lifecycle](https://docs.cloud.google.com/compute/docs/instances/spot),
  [Compute API scheduling fields](https://docs.cloud.google.com/compute/docs/reference/rest/v1/instances).
- [Backstage OIDC](https://backstage.io/docs/auth/oidc/),
  [OpenCost GCP](https://opencost.io/docs/configuration/gcp/),
  [OpenCost custom pricing](https://opencost.io/docs/configuration/on-prem/),
  [GCP free trial](https://docs.cloud.google.com/free/docs/free-cloud-features).
- [AWS IMDSv2](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/configuring-instance-metadata-service.html),
  [GCP service-account metadata access](https://docs.cloud.google.com/iam/docs/best-practices-service-accounts),
  [Kubernetes policy semantics](https://kubernetes.io/docs/concepts/services-networking/network-policies/).

## GCP cost refresh: Iowa / us-central1

The primary [on-demand table](https://cloud.google.com/products/compute/pricing/general-purpose?hl=en)
explicitly labels Iowa and shows these USD hourly prices:

| Type | On-demand/hour | 730-hour compute only |
|:--|--:|--:|
| e2-small | 0.016752855 | 12.23 |
| e2-medium | 0.033505710 | 24.46 |
| e2-standard-2 | 0.067011420 | 48.92 |

The [Spot table](https://cloud.google.com/spot-vms/pricing?hl=en) shows Iowa
`e2-standard-2` at **$0.040212/hour** on the checked page. This is a variable
price, not a promised discount or evidence of capacity. At average 0.5 worker,
compute is $48.92 + $14.68 = **$63.60/month**, leaving $36.40 of the $100 ceiling
for all other costs. Continuous two-worker usage is **$107.63/month for compute
alone**, above the ceiling. Node caps do not cap the bill. Review worker-hours
and the complete calculator export before approval. No commitments are assumed.

## AWS Spot refresh: Hyderabad / ap-south-2

Fetched again from the primary [Spot Advisor data](https://spot-bid-advisor.s3.amazonaws.com/spot-advisor-data.json).
HTTP `Last-Modified` is still **Fri, 20 Mar 2026 23:38:55 GMT**. A new fetch does
not make the underlying data current. SHA256:
`f2bd345cbf48629e9ba32d127dd989aada8db3c099c21f54e941611d034e32be`.

| Linux instance | Savings field `s` (%) | Interruption bucket `r` | Source label |
|:--|--:|--:|:--|
| t4g.small | 71 | 1 | 5–10% |
| t4g.medium | 56 | 0 | <5% |
| m6g.large | 66 | 1 | 5–10% |
| t3.medium | 67 | 0 | <5% |

These are stale advisor statistics, not Spot quotes. U9 remains open for fresh,
account/zone-specific price and capacity evidence. The $50 AWS ceiling has not
been validated by a live run or a complete refreshed estimate.

Reproduce without cloud credentials:

```bash
curl -q -fsSL -D /tmp/havcon-spot-headers.txt \
  -o /tmp/havcon-spot.json https://spot-bid-advisor.s3.amazonaws.com/spot-advisor-data.json
python3 - <<'PY'
import hashlib, json
from pathlib import Path
p = Path('/tmp/havcon-spot.json')
d = json.loads(p.read_text())
print('sha256', hashlib.sha256(p.read_bytes()).hexdigest())
print('ranges', d['ranges'])
for name in ('t4g.small', 't4g.medium', 'm6g.large', 't3.medium'):
    print(name, d['spot_advisor']['ap-south-2']['Linux'][name])
print(Path('/tmp/havcon-spot-headers.txt').read_text())
PY
```

## Stop items before provisioning code is considered ready

1. Owner/account inputs and explicit PR approval are missing. The existing AWS
   NAT/bastion module is unsuitable and is left unchanged.
2. Select supported release pins and verify the complete bootstrap/provider-ID,
   scale-from-zero templates, minimal cloud IAM and SSM/IAP setup for those pins.
3. Resolve the GCP hard-cap mechanism. CA's `0:2` bound is a CA setting, while
   a second Compute Engine autoscaler conflicts with CA. Do not invent a MIG
   `max_replicas` resource argument; review project quota as the additional bound.
4. Prove CA/NTH cloud access without giving ordinary pods node credentials,
   including on the permanent node. Pinning CA to that node is not isolation.
   Privileged infrastructure exceptions need a reviewed design; hostNetwork is
   not a general workload workaround.
5. Write and validate provider-managed snapshot/restore Terraform and a private
   bootstrap-token path before asking to execute S7 or the cloud spike.

The single static credential exception remains the zone-scoped Cloudflare token.
No API key or service-account key is created to bypass these unknowns.

## AWS runtime preparation, 2026-12-13

The separate `aws-spike` root now pins K3s v1.36.7+k3s1, matching CA v1.36.2
and NTH v1.25.7. See [provenance](../../terraform/modules/aws-k3s/UPSTREAM.md)
and [lifecycle runbook](aws-k3s-runtime.md). One t4g.medium permanent server,
same-shape ARM Spot alternatives, scoped instance-role bootstrap/CA permissions,
IMDSv2 hop limit one, no public SSH, native S3 locking, and optional quiesced
SQLite disk snapshot/isolated restore are implemented for review. Terraform
never stores token values; the server publishes an agent-only secure token.
These choices narrow candidates; they resolve no live acceptance criterion.
Selected-node AEMM setup and all live S1/S2/S4/S6/S7 results remain open. GCP
inputs/provisioning remain blocked. The foundation apply is awaiting its owner
phase-approval gate; no resources were created by this preparation.

The owner explicitly requires retaining foundation resources after runtime
validation. Foundation state is outside the disposable root. A fail-closed plan
checker rejects foundation keys/types, wrong account/backend, unrelated resources
and missing spike tags; teardown still needs provider-side absence evidence.
