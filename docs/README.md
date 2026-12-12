# Docs

| Document | Purpose |
|:--|:--|
| [design/mgmt-and-preprod-k3s.md](design/mgmt-and-preprod-k3s.md) | Architecture, decisions with alternatives, security and OIDC, cost controls and estimate, risks, decisions needed from the owner |
| [design/codex-handoff-prompt.md](design/codex-handoff-prompt.md) | Ready-to-paste prompt for the implementing agent |
| [design/implementation-spec.md](design/implementation-spec.md) | Requirements, acceptance checks per phase, unknowns, runbook outline, ground rules for the implementer |

## Flow in one picture

1. Developer pushes app code to an app repo. CI builds and pushes the image to GHCR using GitHub OIDC, no stored keys.
2. Image Updater writes the new tag to this repo (`envs/<env>/...`).
3. The Argo CD hub on the GCP `mgmt` cluster syncs `argocd-apps/<cluster>` to that cluster (AWS `preprod` today; local kind keeps its own Argo CD).
4. Workload growth leaves pods Pending; Cluster Autoscaler adds spot nodes; interruptions are drained by the node termination handlers.
5. Havcon watches the workloads and opens remediation pull requests into `envs/<env>/`; `prod=true` overlays require human approval.
6. People sign in to Argo CD (and Backstage later) through one IdP, Dex federating a GitHub organization.

Status: design only. No cloud resources exist yet.
