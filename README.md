# ship-boring-ops

GitOps repository for the environments KubeNivarak operates on.

## Layout

```
apps/sample-api/          # the workload source (demo target for the agent)
envs/prod-aws/            # one folder per environment
envs/staging-aws/
envs/prod-gcp/
envs/dev-kubekloud/
```

KubeNivarak opens remediation pull requests into `envs/<environment>/...` using
`GITHUB_REPO=santoshkatageri/ship-boring-ops` and `GITHUB_ENV_DIR=envs/<environment>`.

## Render an environment

```bash
kustomize build envs/prod-aws
kubectl apply -k envs/prod-aws
```

## Why a workload exists here

KubeNivarak is an observer: it triages crash loops and rightsizes over-provisioned
workloads. With no workload in the cluster there is nothing to observe, so `sample-api`
is included as a deliberately over-provisioned target that gives the FinOps path a real
resource request to shrink.
