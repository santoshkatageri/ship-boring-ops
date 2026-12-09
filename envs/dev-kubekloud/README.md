# dev-kubekloud

This folder is the GitOps target for **dev-kubekloud**.

KubeNivarak opens remediation pull requests against files under this folder via:
- `GITHUB_REPO=santoshkatageri/ship-boring-ops`
- `GITHUB_ENV_DIR=envs/dev-kubekloud`

## How to use

1. Put this environment's deployment manifests/Helm values here.
2. Keep application structure stable so PRs can patch known file paths.
3. Use Argo CD / Flux to sync this folder into the cluster.
