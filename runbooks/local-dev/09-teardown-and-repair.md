# 9. Teardown and repair

| Goal | Command |
|:--|:--|
| Pause the cluster, keep state | `make stop`, later `make start` |
| Rebuild a cluster that was deleted outside Terraform | `make repair` |
| Re-install Argo CD and Image Updater | `make argocd` |
| Destroy everything | `make down` |

## Stop and start

`make stop` stops the kind node containers. `make start` starts them and waits for the nodes to be
Ready. Workloads come back by themselves.

## Repair

If the cluster was deleted with `kind delete cluster` or from OrbStack, Terraform errors on refresh.
`make repair` recreates the cluster without refreshing. It does not reinstall the platform:
run `make argocd` afterwards. The Secret `ship-boring-ops-writeback` lives in the cluster, so
recreate it from `~/.havcon-secrets/` (page 3) after a repair or a destroy.

## Destroy

```bash
make down
```

This deletes the cluster and the kubeconfig. Git and GHCR are untouched, so
`make up` plus the Secret (page 3) rebuilds the same state from Git.

Never commit `terraform.tfstate`, kubeconfigs or anything under `~/.havcon-secrets/`.
