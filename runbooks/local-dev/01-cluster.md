# 1. Bring up the cluster

The local cluster is **kind** (upstream Kubernetes, nodes are Docker containers in OrbStack),
created by Terraform with the `tehcyx/kind` provider. It is not k3s. The k3s, hardening and
patching Ansible roles are for the EC2 environments only.

## Create

```bash
make up                 # 1 control plane + 1 worker
make up WORKERS=2       # or 2 workers
```

`make up` runs, in order: `terraform init`, `terraform apply`, waits for the nodes to be Ready,
then `make argocd` (page 2). It ends by printing:

```
export KUBECONFIG=/Users/<you>/.kube/havcon-dev.yaml
```

Terraform writes that kubeconfig itself. The context name is `kind-havcon-dev`.

## Check

```bash
export KUBECONFIG=~/.kube/havcon-dev.yaml
make status
kubectl get nodes
```

Expected: every node `Ready`, one `control-plane` plus the workers. Node names are
`havcon-dev-control-plane` and `havcon-dev-worker` (`-worker2`, ...).

## Where things live

| What | Path |
|:--|:--|
| Environment | `terraform/environments/local-dev/` |
| Cluster module | `terraform/modules/local-kind/` |
| Terraform state | `terraform/environments/local-dev/terraform.tfstate` (git-ignored, never commit) |
| Kubeconfig | `~/.kube/havcon-dev.yaml` (outside the repo) |

## Notes

- The kind node image sets the Kubernetes version (`node_image` variable).
- kind has no ingress controller and no LoadBalancer. Reach services with
  `kubectl port-forward`. That is why `envs/local-dev` drops the Ingress.
