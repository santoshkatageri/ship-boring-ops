# HavCon chaos test and self-heal on the local kind cluster

Cluster: kind `havcon-dev` (`KUBECONFIG=~/.kube/havcon-dev.yaml`). Run on 2026-12-11/12 against
HavCon branch `claude/mvp-fixes-chaos-test`. Raw logs: [`evidence/havcon-chaos/`](evidence/havcon-chaos/).

## What was set up

| Piece | Where | Notes |
|:--|:--|:--|
| Chaos workloads | namespace `chaos`, `platform/chaos/scenarios/` | `scripts/chaos.sh up\|break\|down` |
| kube-monkey v0.7.1 (chart 1.11.1) | namespace `kube-monkey`, `platform/chaos/kube-monkey-values.yaml` | whitelisted to `chaos`; only workloads with `kube-monkey/enabled` labels; debug mode, 5 minute rounds |
| Argo-managed app | `platform/chaos/argocd-app-gitops.yaml` -> namespace `chaos-gitops` | tracks branch `havcon-chaos-test` (not main), path `envs/chaos-test` |
| HavCon | run on the Mac with `HAVCON_CLUSTER=kubernetes`, Postgres+pgmq in a local container | **not deployed in the cluster**; Slack and the PR were dry-run |

kube-monkey only deletes pods. The OOM, crash loop, image and config failures come from the
scenario manifests; kube-monkey covers the "pod killed" case. The existing Argo CD apps,
`argocd`, `kube-system` and `public-gists-parser` were not touched.

## Run it

```bash
export KUBECONFIG=~/.kube/havcon-dev.yaml
./scripts/chaos.sh up            # healthy baselines + always-broken workloads
./scripts/chaos.sh break         # roll out bad releases on top of the baselines
helm repo add kubemonkey https://asobti.github.io/kube-monkey/charts/repo
helm upgrade --install kube-monkey kubemonkey/kube-monkey --version 1.11.1 \
  -n kube-monkey --create-namespace -f platform/chaos/kube-monkey-values.yaml
# HavCon (from the havcon repo), one pass per run:
HAVCON_CLUSTER=kubernetes HAVCON_STORE=postgres DATABASE_URL=... HAVCON_WATCH_NAMESPACES=chaos \
  HAVCON_DRY_RUN=1 python -m src.workflows.watcher --once
./scripts/chaos.sh down          # scale chaos to 0, keep the namespace
```

Quirk: `chaos.sh break` uses `kubectl apply`, which does not remove fields that HavCon added by
patching earlier. After a heal, re-breaking `cfg-crash` does not re-break it (the env var stays).

## Approval policy used

`HAVCON_PROD=1` (human approval) for the first pass, unset (auto-approve) for the second. In
auto mode the process logged:

> `Havcon approval mode: AUTO-APPROVE (HAVCON_PROD is not set). Fixes are applied WITHOUT human approval. Set HAVCON_PROD=1 on production.`

and wrote an `approval_mode` audit row. **Risk: a production deployment that forgets
`HAVCON_PROD=1` auto-applies fixes.** The `prod` and `prod-dr` overlays set it.

## Results per scenario

Times are from the logs (UTC audit timestamps; the shell clock is UTC+5:30).

| Scenario | Trigger | HavCon detected | Diagnosis | Fix | Recovery | Evidence |
|:--|:--|:--|:--|:--|:--|:--|
| OOMKilled | `oom-app` allocates 200Mi, limit 128Mi | `OOMKilled` (pod was flipping between `Error`/`CrashLoopBackOff`) | "container was OOMKilled at its 128Mi memory limit" | approval mode: limit 128Mi -> 384Mi; PR rendered as a one-line diff; approver applied it with `kubectl apply` | Running 1 s after apply, log shows `allocated 200Mi` | `01`, `03`, `04` |
| CrashLoopBackOff, bad config | `cfg-crash` release 2 drops `DB_URL`, exits 1 | `CrashLoopBackOff` | "the process exits because required configuration/environment is missing or invalid" | auto: roll back `command` and `env` to revision 1 | new pod Running 45 s after the run | `05`, `06` |
| ImagePullBackOff | `image-bad` release 2 uses `busybox:9.99.99-does-not-exist` | `ImagePullBackOff` | "the image cannot be pulled", event quotes the registry `not found` | auto: roll back `image` | Running | `05`, `06`, `13` |
| Missing ConfigMap | `cm-missing` release 2 references a ConfigMap that does not exist | `CreateContainerConfigError` | event quoted: `configmap "feature-flags-not-created" not found` | auto: roll back `env` | Running | `05`, `06`, `13` |
| Unschedulable | `too-big` requests 512Gi memory | `Unschedulable` | `0/2 nodes ... 1 Insufficient memory, 1 node(s) had untolerated taint(s)` | auto: request 512Gi -> 1984Mi (a quarter of the largest node) | Running 44 s after the run | `05`, `06`, `07` |
| Readiness probe failing | `not-ready` probes a file that never exists | `ReadinessProbeFailing` once older than 3 min | event quoted: `cat: can't open '/tmp/ready'` | **none**: no safe automatic change; proposal says "needs a human" | not healed | `01`, `05`, `13` |
| Pod kills | kube-monkey killed a `monkey-victim` pod at 19:06:51 UTC | **not an incident**: the Deployment replaced the pod in seconds | n/a | n/a | replacement Running | `11` |
| Bad release on an Argo CD app | commit `63e485d` on `havcon-chaos-test` sets a bad image tag | `ImagePullBackOff` on `chaos-gitops/gitops-app` | as above | see below | Argo `Synced/Healthy` 8 s after HavCon's commit | `09`, `10` |

### Dedupe

One proposal per incident across separate processes: first pass created proposals 21 to 26 (one per
workload); the immediate second pass printed `No crash incidents detected.` (`01`, `02`). The key
is namespace + workload, because a crash loop flips between `OOMKilled`, `CrashLoopBackOff` and
`Error` while it is one incident (an earlier run produced a second proposal for `oom-app` for
exactly that reason).

### Argo CD path: no fight between HavCon and Argo

1. Auto mode, no GitOps checkout configured (`09`): HavCon refused to patch the Deployment:
   `managed by Argo CD app 'havcon-chaos-gitops': a direct patch would be reverted; approve to open a PR`.
   The Deployment kept the bad image.
2. Auto mode with `HAVCON_GITOPS_PUSH=1` (`10`): HavCon committed `5190377` to the test branch
   (one line: `image: busybox:9.99.99-bad-release` -> `busybox:1.36`), Argo synced it and the
   rollout completed. Elapsed from HavCon start to rollout complete: 8 s (00:33:14 to 00:33:22
   local), with a manual hard refresh of the Argo app to skip its poll interval.

### Rate limit

After the auto-heals, `chaos.sh break` re-broke two workloads. The next pass (`12`) detected them
and refused: `auto-heal rate limit reached (1/1 per hour); needs approval`. They stayed broken
until scale-down.

## Not healed or not tested

- Readiness failures: reported only.
- Real Slack, real GitHub PR creation, OpenCost, the LLM agents and HavCon running inside the
  cluster were not exercised. Dollar figures in the analysis come from the simulated cost model
  (the analysis says so); they do not describe this cluster.
- Stale proposals: when a workload is healed in auto mode, an older pending proposal for it stays
  in the queue (a human could still click Approve). Not handled.
- The `too-big` fix leaves the 512Gi memory limit in place.
- Image Updater bad releases and kustomize `images:` overrides: not tested. The bad release here
  was a manual commit.
- Other cases (evicted pods, stuck rollouts, HPA at max, PVC Pending, no-endpoints Service,
  Argo Application Degraded/OutOfSync, GitHub Actions failures) are in the HavCon
  [failure catalog](https://github.com/santoshkatageri/havcon/blob/claude/mvp-fixes-chaos-test/docs/failure-catalog.md) as planned.

## End state

`chaos` is scaled to 0 and left in place. `chaos-gitops/gitops-app` is scaled to 0 by a commit on
`havcon-chaos-test` (a direct scale would be reverted by Argo). kube-monkey stays installed and
only acts on workloads in `chaos` that carry its labels.
