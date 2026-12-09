# Promotion path

Rollout order for `public-gists-parser`. Each step is a separate pull request into
this repository, so a promotion is reviewable and revertible on its own.

| Step | Environment | Folder | Role | Replicas | Image tag |
|--:|:--|:--|:--|--:|:--|
| 1 | dev-kubekloud | `envs/dev-kubekloud` | development | 1 | `0.1.0-dev` |
| 2 | staging-aws | `envs/staging-aws` | staging | 2 | `0.1.0` |
| 3 | prod-aws | `envs/prod-aws` | production | 3 | `0.1.0` |
| 4 | prod-gcp | `envs/prod-gcp` | disaster recovery | 1 | `0.1.0` |

## Step 1 — dev-kubekloud

The only environment that runs a mutable tag (`0.1.0-dev`). Everything is exercised
here first: probes, ingress, NetworkPolicy egress to `api.github.com`, and the
KubeNivarak watcher. Nothing is promoted until the pod has stayed ready through at
least one full probe cycle.

## Step 2 — staging-aws

Same image tag that production will receive. Staging exists to catch what dev cannot:
real load-balancer behaviour, real DNS, and the AWS-specific network path. The
manifests differ from production only in replica count and resource size, so a
staging pass is a meaningful signal.

## Step 3 — prod-aws

Three replicas with a PodDisruptionBudget of `minAvailable: 2`, so a node drain can
never take more than one replica at a time. This is also the environment the FinOps
path targets: requests are deliberately set at 2 CPU and 2Gi, far above what the
service needs, so the agent has a real gap to propose closing.

## Step 4 — prod-gcp (disaster recovery)

A warm standby, not a second production site. It runs one replica at
`500m`/`512Mi` so the image, config and network policy stay proven, while costing
almost nothing to hold. It is deliberately excluded from the FinOps rightsizing
targets: shrinking a standby that is already minimal produces noise, not savings.

### Failing over to GCP

1. Raise `replicas` from 1 to 3 in `envs/prod-gcp/public-gists-parser/deployment.yaml`.
2. Raise requests and limits to the production values (`2`/`2Gi` requests,
   `4`/`4Gi` limits) so the standby can carry production traffic.
3. Add a PodDisruptionBudget with `minAvailable: 2`.
4. Repoint DNS from `gists-prod-aws.example.com` to `gists-dr-gcp.example.com`.
5. Confirm readiness on all three replicas before cutting DNS over.

### Failing back

Reverse the four manifest changes, wait for `prod-aws` to report three ready
replicas, then move DNS back. Keep the GCP replicas at production size until the
next scheduled drill, so a second failure during failback does not land on a
single-replica standby.

## What is not automated

Promotion is a human-opened pull request, not an automated pipeline. That is
deliberate: KubeNivarak already opens pull requests, and an automated promoter
would race it for the same files. Automate promotion only after the agent's
remediation path is stable and the two can be ordered explicitly.
