# Mealie adoption and India support plan

Decision recorded 2026-12-16: use upstream Mealie and its own web UI as the
application, then extend support for Indian users based on pilot evidence.
The standalone Flutter product and separate mobile-client integration were
explored alternatives. This roadmap selects the Mealie approach.

This document is a plan. Only the deployment preparation and local validation
described below have been completed. Indian content, localisation, dietitian
workflows, AI configuration, billing and public hosting are not implemented by
this documentation change.

## Starting point

- Deployment preparation: [PR #6](https://github.com/santoshkatageri/ship-boring-ops/pull/6).
- Upstream image: v3.33.0, pinned to the multi-platform digest in
  [`deployment.yaml`](../../apps/mealie/base/deployment.yaml).
- Existing functionality: recipes, foods/units/tags, meal plans, shopping lists,
  users/groups/households, backups and optional AI imports.
- Standalone local and AWS K3s preprod overlays; one SQLite writer and retained
  node-local PVC. The preprod pod selects the permanent On-Demand node.
- Local startup, HTTP and replacement-pod persistence passed on 2026-12-15.
  See [observed evidence](../runbooks/mealie-validation.md).
- AWS preprod remains unprovisioned by this application work. Infrastructure
  approvals and live validation remain separate. Foundation must be retained.

Keep upstream source/image unchanged during the first adoption stage. Use
configuration, authorised recipe content and current application workflows first.
Record a demonstrated gap before introducing a maintained source extension.

## What upstream can provide

| Requirement | Starting approach | Limit / later work |
| --- | --- | --- |
| Web/mobile-browser application | Existing Mealie UI | Validate usability on pilot customers' phones; no native-client dependency |
| Name, logo and colours | Existing branding/theme settings | Brand name/assets still need owner selection; preserve legal notices |
| Regional dishes and ingredient names | Recipes, foods, tags and units | Content must have provenance and reuse permission |
| Vegetarian, Jain and other preferences | Reviewed recipe tags and filters | Tags do not establish clinical suitability or allergen safety |
| Family meal planning and groceries | Existing plans and shopping lists | Validate actual sharing and permissions with synthetic users |
| Hindi/Kannada interface | Translation work | Neither locale is present in the pinned release's locale directory |
| Recipe import with AI | Existing group-configured provider support | Requires provider choice, private key, budget and evaluated output |
| Dietitian client roster and plan assignment | Workflow discovery first | Requires explicit access model, APIs/UI and likely data-model changes |
| AI-assisted personalised plan drafting | Later application extension | Not supplied by enabling Mealie's AI import setting |
| Customer subscriptions | Manual pilot arrangement initially | Automated billing/provisioning is later work |

Relevant upstream references, checked 2026-12-16:
[features](https://mealie.io/documentation/getting-started/features/),
[configuration/branding](https://mealie.io/documentation/getting-started/installation/backend-config/),
[AI providers](https://mealie.io/documentation/getting-started/installation/ai-providers/),
[permissions](https://mealie.io/documentation/getting-started/usage/permissions-and-public-access/),
[pinned locale directory](https://github.com/mealie-recipes/mealie/tree/v3.33.0/frontend/app/lang/locales),
[pinned user model](https://github.com/mealie-recipes/mealie/blob/v3.33.0/mealie/db/models/users/users.py).

## Stage 1 — English-first Indian-content pilot

Prepare an India pilot content pack using original or explicitly authorised
recipes. Begin with 10–20 recipes covering the pilot region, not an attempted
all-India catalogue. Each recipe records its source/author, portions, ingredient
quantities and any uncertainty. Include familiar ingredient aliases for search.
Start with English recipe names/descriptions and optionally local-script aliases;
this is content localisation, not a translated application UI.

Use grams and mL as the calculation reference. A katori, cup, spoon or roti label
must have a documented serving quantity when used in a plan. Container volume
does not imply a universal ingredient weight. Mealie's unit catalogue is not
assumed to provide ingredient-specific volume-to-mass conversion. Missing or
unverified nutrient values stay marked unknown; no invented totals.

Configure Asia/Kolkata, invite-only access, selected branding and existing
application settings in a reviewed deployment change. Create a seven-day sample
meal plan and shopping list using the curated recipes. Keep the first pilot on
synthetic accounts until access and recovery checks are complete.

Acceptance/evidence:

- Content manifest records recipe identifiers, provenance, serving definitions
  and reviewer sign-off; reimport cannot overwrite unrelated recipes/users.
- A pilot user can find recipes by agreed ingredient aliases, use a seven-day
  plan, adjust documented servings and produce a shopping list on a phone.
- Recipes, plan and shopping list survive replacement of the pod.
- An off-cluster backup is restored into a separate empty test instance and the
  marker recipe/plan is verified. A successful backup job alone is insufficient.
- Two synthetic users from separate groups cannot read/change each other's
  protected data through direct API requests. Record expected 403/404 outcomes.
  Separately document intentional recipe sharing between households in a group.

## Stage 2 — Pilot-led localisation

Interview five dietitians and a small set of household users. Select the first
UI language based on their needs: Hindi or Kannada are candidates, not a decided
requirement. Record the main tasks, terminology and points of confusion.

Use the upstream translation workflow where possible. If shipping a translation
requires a source change, propose a small, versioned patch and evaluate upstream
contribution before creating a long-lived fork. Test navigation, dates, quantities,
plural forms, fallback text, Indic font rendering, line wrapping and form errors
on the supported browsers/devices. Dietitian-facing vocabulary needs human review.

Acceptance/evidence:

- Reviewed glossary and translation coverage for the pilot's main journeys.
- No raw translation keys or broken forms when the selected language is active;
  fallback behavior is recorded for incomplete coverage.
- Pilot users complete recipe discovery, planning and shopping-list tasks on
  their devices; issues and task outcomes are captured without publishing PII.

## Stage 3 — Assisted import and paid pilot readiness

Evaluate existing Mealie AI import/parser features with authorised text and
recipe images. Configure one compatible provider through supported group
settings after choosing a model/provider and spending limit. Keep credentials
private and server-side; never add them to Git, ConfigMaps or browser code.
Record who can invoke AI and what data the provider receives.

Use a small reviewed evaluation set: extraction completeness, ingredient names,
quantities, portions, source attribution and failure/timeout behavior. AI output
is a draft. A person confirms it before it becomes an approved pilot recipe;
the review step must be demonstrated rather than assumed to be an enforced
upstream approval mechanism. New mandatory approval states require development.

Before a public/paid pilot, complete TLS/hostname, email recovery/invitations,
access tests, off-cluster recovery, support arrangements and the applicable
privacy/licensing review. These are release tasks, not claims that the current
private validation stack is ready for customer records. Define retention and
export/deletion processes, and document AI processing of any customer information.

Acceptance/evidence:

- Reviewed import results, identified errors, failure handling and actual usage
  cost; no credentials or customer data in the evidence.
- Provider credentials are absent from bundled browser assets, unauthorised API
  responses and logs; authorised setup uses the supported private administration path.
- Budget/rate-limit behavior and a provider-disable procedure are exercised.
  Record whether each limit is enforced by Mealie, the provider or an operator.
- Actual pilot access and password recovery work; backup restore and permission
  negative tests pass on the target environment.
- At least two dietitians commit to the agreed pilot terms and use the workflow
  repeatedly. These are validation targets, not evidence of market demand today.

## Stage 4 — Dietitian extensions after workflow validation

Prioritise a single end-to-end addition: dietitian selects an assigned client,
prepares a draft plan, reviews it and publishes that version to the client.
Measure this workflow before adding broader practice-management features.

Mealie users have one group association and an optional household association;
the current schema is not a ready-made multi-clinic/dietitian assignment model.
Household recipe sharing must not be treated as a private patient-record boundary.
Design clinic/client ownership, explicit dietitian assignments, per-record checks,
plan version/status and audit history in the backend as well as the UI. Avoid
using a global administrator credential as the ordinary dietitian/client identity.

Build new pages in the existing Mealie UI and narrowly scoped backend modules.
Keep private consultation records distinct from shared recipe content. Decide
the data model, migration/rollback and PostgreSQL transition from measured needs;
do not change the current database configuration as part of this roadmap.

Later AI plan assistance should retrieve reviewed recipe IDs and measured
portions, apply deterministic checks, and return editable drafts. Dietitians
approve personalised plans before clients receive them. Compute nutrient totals
from verified data; flag missing values and constraints. Do not treat generated
text as validated nutrient calculations. Log approvals/changes and test tenant
isolation, replay/idempotency and provider failures.

Any source extension keeps an upstream base/tag, bounded change list, tests,
migrations and a corresponding-source offer for network users under AGPL-3.0.
Preserve notices and describe the service's own branding without implying upstream
endorsement. See the [pinned licence](https://github.com/mealie-recipes/mealie/blob/v3.33.0/LICENSE).

## Prioritised delivery backlog

| Order | Deliverable | Dependency / evidence |
| --- | --- | --- |
| 1 | Confirm pilot region, language candidates and 2–3 dietitian partners | Task interview notes and agreed success measures |
| 2 | Original/authorised Indian recipe and serving pack | Provenance, reviewed portions and import plan |
| 3 | Stock-UI meal-plan/shopping-list exercise | Synthetic user, mobile task and persistence evidence |
| 4 | Group/household permission and recovery proof | Negative API tests and isolated off-cluster restore |
| 5 | First-language contribution/patch proposal | Glossary, measured gaps and browser validation |
| 6 | Existing AI import evaluation | Private provider setup, reviewed fixtures, usage/cost report |
| 7 | Public/paid pilot readiness | Target-environment access, recovery and operating evidence |
| 8 | Dietitian assignment/draft/publish vertical slice | Explicit permission/data model and passing isolation tests |
| 9 | AI-assisted plan draft and later automated billing | Validated professional workflow, budget and provider controls |

## Effort and decisions

Planning ranges for one experienced engineer with AI-assisted development and
regular owner/dietitian feedback: Stage 1 about 1–2 engineer-weeks; initial
localisation about 1–2 more; existing AI import evaluation and pilot hardening
about 1–2 more. Allow a 2–4 calendar-week user pilot after the core checks pass.
Stages can overlap, but calendar time depends on content review, infrastructure,
translation acceptance and participant availability. These are planning ranges,
not a delivery commitment or a claim that a complete paid service takes six weeks.
Scope/estimate Stage 4 separately after the assignment/access design is reviewed.

Owner decisions needed when implementing, not to adopt this plan:

- Pilot region, participating dietitians, first UI language and brand assets.
- Content/nutrient-data provenance and reuse rights; who validates serving data.
- Approved customer-data scope, access rules, AI provider/data handling and budget.
- Public-hosting readiness and pilot commercial terms.

Measure meal-plan preparation time, successful mobile tasks, repeat usage,
correction rate, support burden and willingness to renew. Expand based on those
results. The plan itself creates no cloud spend or AI usage.

## Deployment and retention

Use the [existing runbook](../runbooks/mealie.md) and application overlays for
deployment. This roadmap creates no resource, changes no image, enables no AI
provider and authorises no new cloud mutation. Existing infrastructure approval
gates continue to apply. After authorised temporary validation, destroy only
runtime resources and preserve foundation buckets/history, OIDC/state roles and
budget. Export any real Mealie data before runtime teardown: foundation retention
does not retain the application's node-local volume.
