# ship-boring-ops

GitOps repository for the environments Havcon operates on.

## Layout

```
envs/prod/            # one folder per environment
envs/staging/
envs/prod-dr/
envs/dev/
```

Each environment folder holds a `kustomization.yaml`, a `namespace.yaml`, and a
`public-gists-parser/` directory with that environment's workload manifests.

The application source lives in its own repository,
[`santoshkatageri/public-gists-parser`](https://github.com/santoshkatageri/public-gists-parser).
This repository holds manifests only, so a manifest change never drags application
code with it and an image bump is a one-line diff.

Havcon opens remediation pull requests into `envs/<environment>/...` using
`GITHUB_REPO=santoshkatageri/ship-boring-ops` and `GITHUB_ENV_DIR=envs/<environment>`.

## Render an environment

```bash
kustomize build envs/prod
kubectl apply -k envs/prod
```

## Why a workload exists here

Havcon is an observer: it triages crash loops and rightsizes over-provisioned
workloads. With no workload in the cluster there is nothing to observe, so
`public-gists-parser` is deployed as a deliberately over-provisioned target that gives
the FinOps path a real resource request to shrink.

## Per-environment differences

Rollout order is dev, then AWS staging, then AWS production, with GCP held as the
disaster-recovery site. See [PROMOTION.md](PROMOTION.md) for the step-by-step path
and the failover procedure.

| Environment | Role | Replicas | CPU request | Memory request | Image tag | PodDisruptionBudget |
|:--|:--|--:|--:|--:|:--|:--|
| dev | development | 1 | 500m | 512Mi | `0.1.0-dev` | none |
| staging | staging | 2 | 1 | 1Gi | `0.1.0` | none |
| prod | production | 3 | 2 | 2Gi | `0.1.0` | minAvailable 2 |
| prod-dr | disaster recovery | 1 | 500m | 512Mi | `0.1.0` | none |

Requests in `prod` are intentionally far above what a single-replica FastAPI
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

## Local cluster (kind, GitOps)

`envs/local-dev` is the overlay for the local kind cluster. It reuses `envs/dev` and drops the Ingress.
Argo CD pulls it, so nothing pushes to the cluster:

```
platform/argocd/          pinned Argo CD install
platform/image-updater/   pinned Argo CD Image Updater install and git settings
platform/bootstrap/       root app (app of apps)
argocd-apps/local-dev/    Application for envs/local-dev, plus the ImageUpdater
scripts/bootstrap-argocd.sh   installs the above and applies the root app
```

CI in `public-gists-parser` publishes `ghcr.io/santoshkatageri/public-gists-parser:sha-<short>`. Image
Updater picks the newest `sha-*` tag and commits it to `envs/local-dev/kustomization.yaml`; Argo CD syncs
it. Image Updater needs the Secret `argocd/ship-boring-ops-writeback`, an SSH deploy key with write access
to this repository. The key is created out of band and never committed.

## Mealie (local validation and AWS preprod)

Mealie is prepared as a separate Kubernetes application using the upstream
release image. Its shared base is in `apps/mealie/base`; standalone overlays are
`envs/local-dev/mealie` and `envs/preprod/mealie`. Both use a single SQLite writer
and persistent storage; preprod stays on the permanent On-Demand K3s node.

```bash
kustomize build envs/local-dev/mealie
kustomize build envs/preprod/mealie
```

Deployment is explicit: the existing local-dev root application does not
automatically install Mealie. Optional manually synced Argo CD applications live
in `argocd-apps/mealie`. See [the Mealie runbook](docs/runbooks/mealie.md) for
validation, context-specific deployment, first login, storage, backups and
retained-data behavior. No AWS provisioning or foundation teardown is included.

The [India adoption roadmap](docs/roadmaps/mealie-india.md) selects upstream
Mealie and its own UI for the first pilot. It sequences authorised regional
content/measurements, localisation, existing AI import evaluation and later
dietitian extensions, with acceptance evidence and effort ranges. These are
planned capabilities; only the deployment preparation is implemented.
