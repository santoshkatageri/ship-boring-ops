# 10. GitHub token for `public-gists-parser` (optional)

Without a token the app calls the GitHub API unauthenticated: 60 requests per hour per egress IP,
after which it returns 503 "GitHub API rate limit exceeded". With a token the limit is 5,000
requests per hour. The app reads the optional `GITHUB_TOKEN` environment variable.

`envs/local-dev` wires it from an **optional** Secret, so the app still starts when the Secret does
not exist. The token is created by hand and never committed.

## Create the token

GitHub, Settings, Developer settings, Personal access tokens, Fine-grained tokens. Give it a short
expiry, repository access "Public repositories (read-only)", and **no** extra permissions. Public
gists need no scope.

## Create the Secret

```bash
export KUBECONFIG=~/.kube/havcon-dev.yaml
read -rs GH_TOKEN && echo          # paste the token; it is not echoed or saved to history
kubectl -n public-gists-parser create secret generic github-token \
  --from-literal=token="$GH_TOKEN"
unset GH_TOKEN
```

Environment variables are read at container start, so restart the pods:

```bash
kubectl -n public-gists-parser rollout restart deploy/public-gists-parser
kubectl -n public-gists-parser rollout status deploy/public-gists-parser
```

Argo CD does not remove the Secret: it is not in Git, so pruning ignores it.

## Check

```bash
kubectl -n public-gists-parser get deploy public-gists-parser \
  -o jsonpath='{.spec.template.spec.containers[0].env[?(@.name=="GITHUB_TOKEN")].valueFrom.secretKeyRef.name}'
# github-token
kubectl -n public-gists-parser port-forward svc/public-gists-parser 8080:80 &
curl -s -o /dev/null -w "%{http_code}\n" localhost:8080/octocat      # 200
kill %1
```

The GitHub quota is visible with
`curl -s -H "Authorization: Bearer $TOKEN" https://api.github.com/rate_limit` (limit 5000 when the token
works). Do not paste the token into chat or tickets.

## Rotate or remove

```bash
kubectl -n public-gists-parser create secret generic github-token \
  --from-literal=token="$NEW" --dry-run=client -o yaml | kubectl apply -f -
kubectl -n public-gists-parser rollout restart deploy/public-gists-parser
```

Remove it with `kubectl -n public-gists-parser delete secret github-token` and a rollout restart. The
app falls back to unauthenticated requests.
