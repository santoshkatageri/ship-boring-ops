# 6. How an image reaches the cluster

1. A push to `main` in `public-gists-parser` (or a manual run of the workflow) runs the tests, then
   builds a multi-arch image and pushes `ghcr.io/santoshkatageri/public-gists-parser:sha-<short>`
   to GHCR. The app repo does not deploy anything.
2. Image Updater polls GHCR (about every 2 minutes). With `newest-build`, `allowTags:
   regexp:^sha-[0-9a-f]{7}$` and `platforms: linux/arm64`, it picks the newest matching build.
3. It commits the new tag to `envs/local-dev/kustomization.yaml` using the deploy key (page 3).
   The commit author is `argocd-image-updater`.
4. Argo CD polls Git (every 3 minutes by default; about 5 was observed), sees the commit, and syncs. Kubernetes pulls the
   image anonymously from GHCR (the package is public) and rolls the Deployment.

Expect up to about 5 minutes from a published image to a new pod, because both steps poll. A
GitHub webhook would make step 4 near-instant, but the cluster is not reachable from GitHub.

## Watch it

```bash
kubectl -n argocd logs -f deploy/argocd-image-updater-controller
```

A successful update logs:

```
Setting new image to ghcr.io/santoshkatageri/public-gists-parser:sha-f2dfa6d
Successfully updated image '...:sha-3b07103' to '...:sha-f2dfa6d'
Committing 1 parameter update(s) for application public-gists-parser-local-dev
Processing results: applications=1 images_considered=1 images_skipped=0 images_updated=1 errors=0
```

The Git history then shows a commit like:

```
deploy(public-gists-parser-local-dev): santoshkatageri/public-gists-parser sha-3b07103 -> sha-f2dfa6d
```

```bash
kubectl -n argocd get application public-gists-parser-local-dev
kubectl -n public-gists-parser get pods -o jsonpath='{.items[*].spec.containers[*].image}'
```

## Roll back

Revert the bot commit, or set `newTag` to an older `sha-*` in a PR. Image Updater would then
move forward again to the newest build, so also pause it: `kubectl -n argocd delete imageupdater
public-gists-parser-local-dev` (the root app recreates it on the next sync, so remove the file
from `argocd-apps/local-dev/` in the same PR if the pin should hold).

## Smoke test

```bash
kubectl -n public-gists-parser port-forward svc/public-gists-parser 8080:80 &
curl -s localhost:8080/_health        # {"status":"ok"}
curl -s -o /dev/null -w "%{http_code}\n" localhost:8080/octocat   # 200
kill %1
```
