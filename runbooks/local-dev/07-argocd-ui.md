# 7. Argo CD UI

```bash
export KUBECONFIG=~/.kube/havcon-dev.yaml
kubectl -n argocd port-forward svc/argocd-server 8081:443
```

Open <https://localhost:8081> (accept the self-signed certificate). Username `admin`.

Initial password:

```bash
kubectl -n argocd get secret argocd-initial-admin-secret -o jsonpath='{.data.password}' | base64 -d; echo
```

Do not paste this into tickets or chat. Change it after first login and delete the initial secret
(`kubectl -n argocd delete secret argocd-initial-admin-secret`).

Stop the port-forward with Ctrl-C. For a one-off check without the UI:
`kubectl -n argocd get application`.
