# Prompt for Codex: implement mgmt (GCP) and preprod (AWS) K3s in ship-boring-ops

You are implementing infrastructure for the repository `santoshkatageri/ship-boring-ops`. The design and requirements were written by another agent and are in this repository. Start by reading, in full and in this order:

1. `docs/README.md`
2. `docs/design/mgmt-and-preprod-k3s.md` (reasoning, verified facts, decisions, risks)
3. `docs/design/implementation-spec.md` (requirements with acceptance checks, unknowns, prerequisites, runbook outline, ground rules)
4. The existing code you will build on: `terraform/` (modules `aws-ec2`, `local-kind`; environments), `ansible/`, `platform/`, `argocd-apps/`, `envs/`, `runbooks/local-dev/`, `PROMOTION.md`.

## Goal
Two K3s clusters, each with one permanent server node plus autoscaled spot workers:
- `mgmt` on GCP `us-central1` (Iowa): Argo CD hub for all environments, standalone Dex as the single OIDC issuer (GitHub org sign-in), External Secrets, OpenCost, later Backstage.
- `preprod` on AWS `ap-south-2` (Hyderabad, opt-in region): workloads for `public-gists-parser` and Havcon, registered with the hub.
- `local-dev` stays on kind with its own Argo CD. Do not change it.

## Decisions already made by the owner (do not reopen)
- AWS region `ap-south-2`; GCP region `us-central1`.
- Domain `learnwithsk.dev`, DNS hosted at Cloudflare. Hostnames in design section 2.7. Records start DNS-only (no proxy).
- GitHub org `havcon-io` (teams `platform-admins` and `viewers` proposed, not yet confirmed). Repos stay under `santoshkatageri`.
- Terraform for cloud resources; Ansible roles shared across providers; app-of-apps; Image Updater git write-back; prod overlays set `HAVCON prod=true` explicitly.
- Budgets: GCP about $100/month for 90 days, AWS about $50/month for 4 months, both from credits (currency assumed USD, unconfirmed). Spot pools capped at 2 nodes per cloud, Cluster Autoscaler `--max-nodes-total` 3, no load balancers, no NAT Gateway, no managed databases.
- Hub credential for preprod: a scoped ServiceAccount token (option A); `argocd-agent` is only evaluated later.

## Hard rules
1. **Create no cloud resource and run no `terraform apply`, `gcloud` or `aws` mutating command until the owner approves that phase in the PR.** Until then deliver code that passes `terraform fmt/validate`, `tflint`, `ansible-lint`, `kustomize build` and `kubeconform`, plus `terraform plan` only where it needs no real account.
2. Work one phase per pull request, branched from `main` (not from the docs branch), in the order: Phase 0 spike, Phase 1 foundations, Phase 2 mgmt, Phase 3 preprod, then 4 and 5. Never merge your own PR. Do not start a phase before the previous one is approved.
3. Use only APIs, flags, chart values and resource arguments you can confirm in primary documentation. Anything tagged **[spike]** in the design is unproven and belongs in Phase 0 with a written result in `docs/runbooks/spike-results-<cloud>.md`. If you are unsure, add it to the PR's "Unknowns" list and stop at that item. Do not guess.
4. No secrets, tokens, kubeconfigs, state files or real `.tfvars` in Git. No long-lived cloud keys anywhere: GitHub Actions OIDC for CI, instance roles / service accounts for nodes. The one allowed static credential is a Cloudflare API token scoped to the `learnwithsk.dev` zone with DNS edit only, held in the cloud secret store and delivered by External Secrets.
5. Tag every resource: `project=havcon`, `env=<mgmt|preprod>`, `owner=santoshkatageri`, `managed-by=terraform`.
6. Each acceptance check in the spec must be runnable by a person and produce evidence (command output or file path) in the PR description. Include negative tests for security checks (for example the API port is unreachable from an unlisted IP).
7. Do not touch `.abacus.donotdelete`, existing `envs/*` manifests, or the local-dev stack except where a phase says so.
8. PR bodies must start with the attribution lines the repository owner requires, mirror any PR template, and list: what changed, evidence for each acceptance check, unknowns, and cost impact.

## Order of work
**Phase 0 (spike, throwaway, small spend, destroyed afterwards)** proves, per cloud: K3s with `--disable-cloud-controller` plus the cloud's provider-id handling so Cluster Autoscaler can match nodes to the instance group (checks S1 to S3); scale from 0 and back; spot interruption handling (AWS NTH IMDS mode, GCP kubelet graceful shutdown); that pods cannot reach node credentials; and a backup method without long-lived keys. Also answer unknowns U1 to U6, O3, and refresh the AWS spot data and GCP prices (U9). Write results in `docs/runbooks/`. Stop and report before Phase 1.

**Phases 1 to 5** follow the requirement tables in the spec. Reuse existing conventions (`argocd-apps/<cluster>/`, `envs/<env>/`, shared Ansible roles, one Terraform module per cloud).

## Ask the owner (in the PR, do not proceed on guesses)
GCP project ID and billing account; AWS account ID and confirmation that the Hyderabad region is enabled; a Cloudflare API token scoped as above (created by the owner, never pasted into Git or a PR); GitHub org team names; admin source IP for API firewall rules; whether the GCP credit is a free trial or another type; what happens when credits expire (decision D10); whether Backstage is built now or later (D4).

## Done means
All checks for the phase pass with evidence in the PR, CI is green, docs and runbooks for the phase exist, no secrets or long-lived keys were added, and the PR states remaining unknowns. Report cost impact against the ceilings above.
