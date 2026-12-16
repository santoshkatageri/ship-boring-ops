# Mealie on Kubernetes

Mealie is the selected application for this deployment, replacing the proposed
MicroBank work. Application source/builds remain upstream; this repository owns
Kubernetes configuration. Existing public-gists-parser environments and AWS
foundation/K3s branches are independent. The [India adoption roadmap](../roadmaps/mealie-india.md)
uses upstream Mealie and its own UI for an English-first regional-content pilot,
then plans localisation and validated dietitian/AI extensions. Those extensions
are not implemented by the deployment manifests.

## Deployment contract

| Setting | Value |
| --- | --- |
| Upstream | [mealie-recipes/mealie](https://github.com/mealie-recipes/mealie) |
| Release | [v3.33.0](https://github.com/mealie-recipes/mealie/releases/tag/v3.33.0), verified 2026-12-15 |
| Image | `ghcr.io/mealie-recipes/mealie:v3.33.0@sha256:43e341f29ce3929e90ba3492e6f72046793bb18833d81138b0b0149903882392` |
| Architectures | Linux AMD64 and ARM64, verified from the pinned registry index |
| Database | SQLite in `/app/data`, one replica, `Recreate` updates |
| Persistence | 5-GiB RWO PVC; kind `standard`, K3s `local-path` |
| Resources | 250m CPU / 512Mi memory request; 1 CPU / 1Gi memory limit |
| Access | ClusterIP 80 → container 9000; localhost port-forward 9925 |
| Security | UID/GID 911, restricted Pod Security, no API token, read-only root, writable data and temporary volumes |
| Preprod placement | `capacity=on-demand`, no Spot toleration |

Mealie recommends SQLite for small installations. Its entrypoint supports starting
directly as UID 911, and its health check uses `/api/app/about`. The deployment
uses these release-specific behaviors. References:
[SQLite installation](https://mealie.io/documentation/getting-started/installation/sqlite/),
[release entrypoint](https://github.com/mealie-recipes/mealie/blob/v3.33.0/docker/entry.sh),
[health check](https://github.com/mealie-recipes/mealie/blob/v3.33.0/docker/healthcheck.sh),
[configuration](https://mealie.io/documentation/getting-started/installation/backend-config/).

Do not scale this deployment above one or switch to RollingUpdate. SQLite and
node-local storage provide no HA. A rollout/node outage causes downtime. A
5-GiB local-path request is not a filesystem quota; monitor the backing disk.
Use a reviewed database/storage design before adding replicas or NAS storage.

## Layout

```text
apps/mealie/base/                 shared workload, PVC, configuration and policy
envs/local-dev/mealie/            standalone kind overlay, mealie-local-dev namespace
envs/preprod/mealie/              standalone K3s overlay, mealie-preprod namespace
argocd-apps/mealie/               opt-in, manually synced Applications
scripts/mealie/                  checksum-verified tools and manifest checks
```

These overlays are separate roots. Existing `envs/local-dev` and its root Argo CD
application do not discover Mealie automatically. Applying a directory containing
both Application files is not the deployment procedure; select one file/target.

## Offline validation

```bash
python3 -m venv /tmp/mealie-checks
/tmp/mealie-checks/bin/pip install -r scripts/mealie/requirements.txt
python3 scripts/mealie/install-check-tools.py --directory /tmp/mealie-bin
export PATH="/tmp/mealie-checks/bin:/tmp/mealie-bin:$PATH"
bash scripts/mealie/validate.sh
```

The script renders both overlays, validates Kubernetes 1.36 schemas and checks
single-writer storage, security, image pinning, namespace separation, node
placement and opt-in Argo CD destinations. Downloads require internet. CI has
read-only repository permissions; it neither uses cluster/cloud credentials nor
deploys resources. It does not prove NetworkPolicy enforcement or AWS readiness.

## Local deployment

Choose the exact local context; never rely on the current context. Confirm that
`standard` is the intended filesystem StorageClass before applying:

```bash
kubectl --context YOUR_LOCAL_CONTEXT get storageclass standard
kubectl --context YOUR_LOCAL_CONTEXT apply -k envs/local-dev/mealie
kubectl --context YOUR_LOCAL_CONTEXT -n mealie-local-dev rollout status deployment/mealie --timeout=300s
kubectl --context YOUR_LOCAL_CONTEXT -n mealie-local-dev port-forward --address 127.0.0.1 service/mealie 9925:80
```

Open <http://localhost:9925>. Follow the upstream
[first-login instructions](https://mealie.io/documentation/getting-started/installation/installation-checklist/)
and change the bootstrap administrator email/password before sharing access.
The upstream bootstrap password is not configurable through a supported deployment
environment variable in this release; this configuration does not invent one or
commit credentials. Account/token signing secrets are generated in persistent
`/app/data`. Keep that directory private and include it in backups.

Signups and API docs are disabled. `HOST_IP` is empty, so forwarded identity/IP
headers are not trusted. No Ingress, NodePort, LoadBalancer, SMTP or OIDC credential
is created. Add reviewed URL/TLS/proxy trust, ingress policy and secret references
before publishing the application. Optional credentials belong in a secret store,
never in a ConfigMap, Git, image build argument or PR description.

## AWS preprod deployment

AWS infrastructure provisioning remains separate and subject to its existing
approval gates. This change creates no cloud resource and destroys no foundation.
Once the approved K3s environment is available, verify its context and prerequisites:

```bash
kubectl --context YOUR_PREPROD_CONTEXT get nodes -l capacity=on-demand
kubectl --context YOUR_PREPROD_CONTEXT get storageclass local-path
kubectl --context YOUR_PREPROD_CONTEXT apply -k envs/preprod/mealie
kubectl --context YOUR_PREPROD_CONTEXT -n mealie-preprod rollout status deployment/mealie --timeout=300s
kubectl --context YOUR_PREPROD_CONTEXT -n mealie-preprod port-forward --address 127.0.0.1 service/mealie 9925:80
```

The permanent node must be schedulable and have disk/memory headroom. Do not add
Spot tolerations to get a Pending stateful pod to schedule. Local-path binds data
to a node and is not an EBS CSI driver or cross-node failover solution.

## GitOps opt-in

After this change is merged to `main`, apply only the selected Application to
the chosen Argo CD installation, then review and manually sync it:

```bash
kubectl --context YOUR_LOCAL_ARGO_CONTEXT apply -f argocd-apps/mealie/local-dev.yaml
# Or, on the management Argo CD, after registration:
kubectl --context YOUR_MANAGEMENT_CONTEXT apply -f argocd-apps/mealie/preprod.yaml
```

The preprod Application requires an Argo CD cluster named `havcon-preprod`.
Confirm the name/registration before syncing; absent registration must fail
instead of silently targeting the management cluster. If Argo CD is installed
directly on preprod, deliberately adapt the destination in a reviewed change.
No auto-sync, image updater or application deletion finalizer is enabled for
Mealie. Registering a cluster does not grant AWS provisioning permissions.

Both Namespace and PVC use `Prune=false,Delete=false` to retain user data during
Argo CD pruning/application deletion. This does not prevent manual namespace/PVC
deletion, cluster deletion, disk loss or Terraform runtime destruction. See
[Argo CD sync options](https://argo-cd.readthedocs.io/en/stable/user-guide/sync-options/).

## Networking, backups and teardown

The NetworkPolicy permits same-namespace clients on 9000, kube-dns, and public
IPv4 HTTP(S) recipe sources. It excludes RFC1918, link-local/metadata and other
special ranges from public egress and grants no IPv6 egress. Additional additive
policies, CNI behavior and service address translation can affect enforcement.
Kind's default kindnet does not enforce NetworkPolicies. Test host/pod metadata
negative controls on the target K3s CNI before claiming isolation. See
[upstream security considerations](https://mealie.io/documentation/getting-started/installation/security/).

Create/download Mealie backups from `/admin/backups` and store them outside the
cluster. For a complete SQLite directory backup, stop Mealie before copying
`/app/data`. Verify a restore into a separate empty instance. Built-in restore
overwrites existing data; require a fresh backup and explicit approval for
restoring over a used instance. See [backup/restore guidance](https://mealie.io/documentation/getting-started/usage/backups-and-restoring/).

Back up before updating the pinned image. Database migrations can make a blind
image rollback unsafe; test the new release and retain a compatible pre-upgrade
backup. No automatic image updates are enabled.

To pause a manually deployed app, scale its Deployment to zero; the PVC remains.
If Argo CD manages it, coordinate the desired replicas first so sync does not
restart it. Do not use `kubectl delete -k` as a pause command: it includes the
namespace and PVC. Deleting either can destroy data, depending on PV reclaim
policy. Back up Mealie **before the previously requested AWS runtime teardown**:
retaining foundation state buckets does not retain this application volume.

## Validation evidence

See `docs/runbooks/mealie-validation.md` for observed results and limitations.
