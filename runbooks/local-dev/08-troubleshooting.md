# 8. Troubleshooting

| Symptom | Cause | Fix |
|:--|:--|:--|
| `The connection to the server localhost:8080 was refused` | `KUBECONFIG` is not set in this shell | `export KUBECONFIG=~/.kube/havcon-dev.yaml` |
| `make up` fails refreshing the cluster | cluster deleted outside Terraform | `make repair` |
| `/octocat` returns 503 "rate limit exceeded" | 60 requests per hour unauthenticated limit used up | page 10: add a `GITHUB_TOKEN` Secret |
| Pods `ImagePullBackOff` | GHCR package is private, or the tag does not exist | make the package public (Packages, Package settings, Change visibility) and check the tag exists |
| Application `OutOfSync` or `ComparisonError` for `envs/local-dev` | file not on the branch Argo CD tracks | `kubectl -n argocd get application <name> -o jsonpath='{.spec.source.targetRevision}'` |
| Root app `Unknown` / path does not exist | `argocd-apps/local-dev` not on `main` yet | merge the PR, then `make argocd` |
| Image Updater logs `Permission denied (publickey)` | deploy key missing, wrong, read-only, or removed | page 3: check the key on GitHub has write access and the Secret exists |
| Image Updater logs a host key error | `argocd-ssh-known-hosts-cm` lacks github.com | restore the default ConfigMap from the Argo CD install |
| `images_considered=1 images_updated=0` | no newer matching tag, or no arm64 variant | check `kubectl -n argocd logs deploy/argocd-image-updater-controller`; confirm the build includes `linux/arm64` |
| Image Updater skips the app on first run | the Application was just created | it picks it up on the next cycle |
| New tag committed but pod not rolled | Argo CD has not polled yet | wait a few minutes, or `kubectl -n argocd annotate application <name> argocd.argoproj.io/refresh=hard --overwrite` |
| `kustomize build` fails on `platform/*` | no network to fetch the pinned remote base | retry; check the version exists upstream |
| Node `NotReady` after laptop sleep | Docker paused containers | `make stop && make start` |

## Useful commands

```bash
kubectl -n argocd get application,imageupdaters
kubectl -n argocd describe application public-gists-parser-local-dev
kubectl -n argocd logs deploy/argocd-image-updater-controller --tail=100
kubectl -n argocd logs deploy/argocd-repo-server --tail=100
kubectl -n public-gists-parser describe pod -l app.kubernetes.io/name=public-gists-parser
```
