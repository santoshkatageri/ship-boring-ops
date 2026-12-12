# Local dev runbook (kind + Argo CD + Image Updater)

How the local cluster `havcon-dev` is built, how a new `public-gists-parser` image reaches it,
and how to fix it when it breaks. Read in order the first time.

| # | Page | Covers |
|--:|:--|:--|
| 1 | [Cluster](01-cluster.md) | `make up`, kubeconfig, Terraform and kind |
| 2 | [Argo CD and Image Updater](02-argocd-and-image-updater.md) | pinned installs, `make argocd` |
| 3 | [Write-back deploy key](03-write-back-deploy-key.md) | generate, install, rotate |
| 4 | [App of apps and `envs/`](04-app-of-apps-and-envs.md) | repo layout, what Argo CD watches |
| 5 | [Add a new app](05-add-an-app.md) | Application, ImageUpdater, overlay |
| 6 | [Image to cluster](06-image-to-cluster.md) | the path from `git push` to a running pod |
| 7 | [Argo CD UI](07-argocd-ui.md) | login and port-forward |
| 8 | [Troubleshooting](08-troubleshooting.md) | symptoms and fixes |
| 9 | [Teardown and repair](09-teardown-and-repair.md) | stop, start, repair, destroy |
| 10 | [GitHub token](10-github-token.md) | optional token for the app, create and rotate |

## The whole flow

```
public-gists-parser repo            GHCR                      ship-boring-ops repo           kind cluster
 push to main / dispatch  ->  CI tests, builds,  ->  Image Updater sees new sha-*  ->  commits newTag to   ->  Argo CD syncs
                              pushes sha-<short>     tag (polls GHCR)                  envs/local-dev          envs/local-dev
```

Nothing pushes into the cluster. GitHub cannot reach a cluster on a laptop, so Argo CD and
Image Updater run inside it and pull.

## Prerequisites

OrbStack (Docker), `terraform` >= 1.6, `kubectl`, `git`, and write access to this repository.
Every command below that talks to the cluster needs the kubeconfig:

```bash
export KUBECONFIG=~/.kube/havcon-dev.yaml
```
