# 3. Write-back deploy key

Image Updater commits the new image tag to this repository over SSH. It uses a **deploy key**
with write access to this one repository, not a personal token.

The private key stays on the Mac at `~/.havcon-secrets/ship-boring-ops-writeback` (directory
mode 700, file mode 600) and in the cluster as the Secret `argocd/ship-boring-ops-writeback`.
It is never committed. This page shows only the public half.

## Generate

```bash
mkdir -p -m 700 ~/.havcon-secrets
ssh-keygen -t ed25519 -N "" -C "argocd-image-updater@havcon-dev" \
  -f ~/.havcon-secrets/ship-boring-ops-writeback
cat ~/.havcon-secrets/ship-boring-ops-writeback.pub
```

## Install on GitHub

Repository, Settings, Deploy keys, Add deploy key. Paste the public key and tick
**Allow write access**.

## Load into the cluster

```bash
kubectl -n argocd create secret generic ship-boring-ops-writeback \
  --from-file=sshPrivateKey=$HOME/.havcon-secrets/ship-boring-ops-writeback \
  --from-literal=insecure=false
```

`insecure=false` makes Image Updater verify GitHub's host key against Argo CD's
`argocd-ssh-known-hosts-cm`.

## Rotate

1. Generate a new key under a new file name (as above).
2. Add the new public key as a second deploy key on GitHub (write access).
3. Replace the Secret:

   ```bash
   kubectl -n argocd create secret generic ship-boring-ops-writeback \
     --from-file=sshPrivateKey=$HOME/.havcon-secrets/ship-boring-ops-writeback-new \
     --from-literal=insecure=false --dry-run=client -o yaml | kubectl apply -f -
   kubectl -n argocd rollout restart deploy/argocd-image-updater-controller
   ```
4. Confirm a write-back works (page 6), then delete the old deploy key on GitHub and shred the old
   private key file.

## Verify

```bash
kubectl -n argocd logs deploy/argocd-image-updater-controller --tail=50 | grep -iE "error|push|commit"
```

No `Permission denied (publickey)` or host key errors means the key works.
