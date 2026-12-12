# 5. Add a new app

Example: an app called `myapp` whose image is `ghcr.io/santoshkatageri/myapp`.

1. **Manifests.** Add `envs/dev/myapp/` (deployment, service, ...) and list them in
   `envs/dev/kustomization.yaml`. Follow `public-gists-parser`: non-root, read-only root
   filesystem, probes, NetworkPolicy.
2. **Overlay.** If `envs/local-dev` should include it, it already does through `../dev`. Add an
   `images:` entry for the new image in `envs/local-dev/kustomization.yaml` with an initial
   `newTag`.
3. **Application.** Copy `argocd-apps/local-dev/public-gists-parser.yaml`, change `metadata.name`,
   `path` and the destination namespace.
4. **ImageUpdater.** Copy `argocd-apps/local-dev/image-updater.yaml`, change `metadata.name`,
   `namePattern`, `imageName` and `manifestTargets.kustomize.name`. Keep the
   `ship-boring-ops-writeback` method and `writeBackTarget`.
5. **Image.** The app's CI must publish `sha-<short>` tags (7 hex characters, the
   `^sha-[0-9a-f]{7}$` filter) and include `linux/arm64`. Make the GHCR package public, or add an
   image pull secret (`pullSecret` in `commonUpdateSettings`).
6. Check locally, then open a PR:

   ```bash
   kustomize build envs/local-dev | grep image:
   ```
7. After merge, the root app creates the Application within about 3 minutes.
