# 2. Argo CD and Image Updater

Both are installed from **pinned** upstream manifests, not `stable`.

| Component | Pin | File |
|:--|:--|:--|
| Argo CD | v3.6.6 | `platform/argocd/kustomization.yaml` |
| Argo CD Image Updater | v1.5.1 (CRD `ImageUpdater`, `argocd-image-updater.argoproj.io/v1alpha1`) | `platform/image-updater/kustomization.yaml` |

## Install or re-install

```bash
make argocd             # same as scripts/bootstrap-argocd.sh local-dev
```

The script is idempotent. It:

1. creates the `argocd` namespace,
2. server-side applies `platform/argocd` and waits for `argocd-server`, `argocd-repo-server`
   and the `argocd-application-controller` StatefulSet,
3. server-side applies `platform/image-updater` and waits for `argocd-image-updater-controller`,
4. warns if the Secret `argocd/ship-boring-ops-writeback` is missing (page 3),
5. applies `platform/bootstrap/root-local-dev.yaml`, the root app (page 4).

## Check

```bash
kubectl -n argocd get pods
kubectl -n argocd get application
kubectl -n argocd get imageupdaters
```

Expected: all `argocd-*` pods `Running`, and `public-gists-parser-local-dev` `Synced` / `Healthy`.

## Upgrade a pin

1. Change the version in the kustomization above.
2. `kustomize build platform/argocd | head` to confirm it resolves.
3. Open a PR, merge, then `make argocd`.

Image Updater's git author and commit message are set by a patch in
`platform/image-updater/kustomization.yaml` (`git.user`, `git.email`, `git.commit-message-template`).
