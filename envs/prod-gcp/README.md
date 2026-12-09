# prod-gcp

This folder is the GitOps target for **prod-gcp**.

KubeNivarak opens remediation pull requests against files under this folder via:
- `GITHUB_REPO=santoshkatageri/ship-boring-ops`
- `GITHUB_ENV_DIR=envs/prod-gcp`

## How to use

1. Put this environment's deployment manifests/Helm values here.
2. Keep application structure stable so PRs can patch known file paths.
3. Use Argo CD / Flux to sync this folder into the cluster.
