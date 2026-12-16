# Mealie deployment validation

Observed on 2026-12-15. These checks cover the prepared deployment and a disposable
local Kubernetes test. **AWS preprod was not provisioned or deployed.**

| Check | Observed result |
| --- | --- |
| Release/image | v3.33.0; immutable multi-platform registry digest verified; AMD64 and ARM64 entries present |
| Rendering/schema | Both overlays rendered; 12 resources valid against Kubernetes 1.36.0 strict schemas, none invalid/skipped |
| Manifest contracts | Both environments passed single-replica/Recreate, PVC/config references, non-root/read-only, pinned image, private Service, retention annotations, egress exclusion and preprod On-Demand placement checks |
| Argo CD contracts | Two opt-in Applications passed destination/path/main/manual-sync checks; preprod requires registered `havcon-preprod` cluster |
| Secret scan | Gitleaks: no leaks |
| Local cluster | Separate `mealie-validation` kind cluster, Kubernetes v1.37.0, Linux ARM64, private kubeconfig; existing clusters unchanged |
| Admission/startup | Restricted namespace accepted the pod; Deployment Ready, PVC Bound with `standard` local-path storage |
| Container security | Actual UID 911; writing `/app` failed with EROFS; writable `/app/data` and `/tmp`; read-only-root startup succeeded |
| HTTP | Loopback-only ephemeral Service port-forward returned frontend HTML 200 and `/api/app/about` 200 with expected release |
| Database | SQLite `PRAGMA quick_check` returned `ok`; bootstrap user existed |
| Restart persistence | A different pod UID became Ready after `rollout restart`; SQLite integrity, user count, signing-key hashes and synthetic volume marker matched the pre-restart checkpoint |
| Local cleanup | Temporary port-forward stopped; disposable kind cluster/test data deleted after successful checks; no AWS resources changed |

The optional `kind load docker-image` preload failed because Docker's local
multi-platform index lacked the AMD64 content. Kubernetes pulled the exact pinned
image directly from GHCR and ran its ARM64 manifest successfully. No image/tag or
security setting was loosened to make the test pass.

The checked node image was
`kindest/node:v1.37.0@sha256:a1ed56cfb0e7b93589bdf97c8cd566405a265939e3620fc4f5de89adff580ae5`.
Application image/provenance and repeatable deployment commands are in
[the runbook](mealie.md). Private test logs and pod snapshots remain outside Git;
no user data, credentials, signing keys or kubeconfigs are published.

Limits: no AMD64 runtime test, AWS K3s/storage/On-Demand-node test, live Argo CD
sync/prune test, TLS/public ingress, SMTP/OIDC setup or backup restore was performed.
Kind's default kindnet does not enforce NetworkPolicies; YAML/contract validation
is not metadata-isolation proof. Verify policy enforcement on the chosen K3s CNI.
Local-path is node-bound storage; the test does not establish HA or disk/node-loss
recovery. Retention annotations do not preserve data through cloud runtime teardown.
