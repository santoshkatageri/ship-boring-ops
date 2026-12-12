# 4. App of apps and the `envs/` layout

```
envs/
  dev/  staging/  prod/  prod-dr/   full manifests per environment (KubeNivarak opens PRs here)
  local-dev/                        overlay on envs/dev for the kind cluster
argocd-apps/
  local-dev/                        what the root app syncs
    public-gists-parser.yaml          Application -> envs/local-dev
    image-updater.yaml                ImageUpdater for that Application
platform/
  argocd/  image-updater/           pinned installs
  bootstrap/root-local-dev.yaml     the root app
scripts/bootstrap-argocd.sh
```

## Why `envs/` was kept

KubeNivarak opens remediation pull requests into `envs/<environment>/...`
(`GITHUB_ENV_DIR=envs/<environment>`). Moving manifests would break that, so `envs/dev` is untouched.

## `envs/local-dev`

A Kustomize overlay that includes `../dev` and:

- deletes the Ingress (kind has no ingress controller),
- sets the image tag under `images:`. **Image Updater rewrites this block.** Do not edit the
  tag by hand, or the next update overwrites it.

Preview what Argo CD will apply:

```bash
kustomize build envs/local-dev | grep -E "^kind:|image:"
```

Expected: Namespace, Service, Deployment, NetworkPolicy, and no Ingress.

## App of apps

`root-local-dev` is applied once (by `make argocd`). It syncs everything in
`argocd-apps/local-dev/` from `main`, with automated sync, prune and self-heal. Adding a file to
that folder and merging it is how a new Application reaches the cluster. Argo CD itself and
Image Updater are installed by the script, not managed by the root app, so a bad merge cannot
remove them.

```bash
kubectl -n argocd get application
```

Expected:

```
NAME                            SYNC STATUS   HEALTH STATUS
root-local-dev                  Synced        Healthy
public-gists-parser-local-dev   Synced        Healthy
```

## Before the first merge

Until these files are on `main`, the root app has nothing to read. To test from a branch, apply
the two child manifests directly with `targetRevision` and the ImageUpdater `branch` pointed at
the branch (in the cluster only), and skip the root app. After the merge, run `make argocd` so
everything points at `main`.
