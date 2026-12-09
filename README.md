# ship-boring-ops

GitOps repository for the environments KubeNivarak operates on.

## Layout

```
envs/prod-aws/            # one folder per environment
envs/staging-aws/
envs/prod-gcp/
envs/dev-kubekloud/
```

Each environment folder holds a `kustomization.yaml`, a `namespace.yaml`, and a
`public-gists-parser/` directory with that environment's workload manifests.

The application source lives in its own repository,
[`santoshkatageri/public-gists-parser`](https://github.com/santoshkatageri/public-gists-parser).
This repository holds manifests only, so a manifest change never drags application
code with it and an image bump is a one-line diff.

KubeNivarak opens remediation pull requests into `envs/<environment>/...` using
`GITHUB_REPO=santoshkatageri/ship-boring-ops` and `GITHUB_ENV_DIR=envs/<environment>`.

## Render an environment

```bash
kustomize build envs/prod-aws
kubectl apply -k envs/prod-aws
```

## Why a workload exists here

KubeNivarak is an observer: it triages crash loops and rightsizes over-provisioned
workloads. With no workload in the cluster there is nothing to observe, so
`public-gists-parser` is deployed as a deliberately over-provisioned target that gives
the FinOps path a real resource request to shrink.

## Per-environment differences

Rollout order is dev, then AWS staging, then AWS production, with GCP held as the
disaster-recovery site. See [PROMOTION.md](PROMOTION.md) for the step-by-step path
and the failover procedure.

| Environment | Role | Replicas | CPU request | Memory request | Image tag | PodDisruptionBudget |
|:--|:--|--:|--:|--:|:--|:--|
| dev-kubekloud | development | 1 | 500m | 512Mi | `0.1.0-dev` | none |
| staging-aws | staging | 2 | 1 | 1Gi | `0.1.0` | none |
| prod-aws | production | 3 | 2 | 2Gi | `0.1.0` | minAvailable 2 |
| prod-gcp | disaster recovery | 1 | 500m | 512Mi | `0.1.0` | none |

Requests in `prod-aws` are intentionally far above what a single-replica FastAPI
service needs. That gap is the FinOps demo: the agent proposes a smaller request, a
human approves in Slack, and the resulting pull request lands on the deployment file
in this repository. The GCP standby is excluded from that path because it is already
at its floor.

## What each environment contains

- `namespace.yaml` — namespace with the restricted Pod Security Standard enforced.
- `public-gists-parser/deployment.yaml` — non-root, read-only root filesystem, all
  capabilities dropped, startup/readiness/liveness probes on `/_health`.
- `public-gists-parser/service.yaml` — ClusterIP on port 80 to container port 8080.
- `public-gists-parser/ingress.yaml` — placeholder host, replace before going live.
- `public-gists-parser/networkpolicy.yaml` — ingress on 8080 only, egress limited to
  DNS and HTTPS.
- `public-gists-parser/pdb.yaml` — prod environments only.

## Deliberately absent

No HorizontalPodAutoscaler. An autoscaler would add replicas in response to load and
muddle the rightsizing story, which is about the size of each replica rather than the
number of them. Add one only after the FinOps demo is retired.

## Image availability

The manifests reference `ghcr.io/santoshkatageri/public-gists-parser`. Build and push
the image before applying, or the pods will sit in `ImagePullBackOff`:

```bash
docker build -t ghcr.io/santoshkatageri/public-gists-parser:0.1.0 .
docker push ghcr.io/santoshkatageri/public-gists-parser:0.1.0
```

If the GHCR package stays private, add an image pull secret to the namespace and
reference it from the deployment's `imagePullSecrets`.
