# KubeNivarak AI Incident Governance Runbook (dev → staging → prod)

This runbook defines how KubeNivarak handles the full incident lifecycle with
AI-assisted automation and human approval gates, rolled out **one environment at a time**:

1. `dev`
2. `staging`
3. `prod`

`prod-dr` is intentionally excluded from automatic remediation and promotion decisions.

## Scope

- AI-driven incident command and orchestration.
- Automated workflow governance with SLA/OLA-based escalation.
- Real-time incident documentation and PIR draft generation.
- 24/7 human-in-the-loop approvals and override authority.
- Continuous playbook improvement using MTTR and escalation outcomes.

## Operating model

| Role | Responsibility | Authority |
|:--|:--|:--|
| KubeNivarak Supervisor (AI) | Coordinates detection, triage, and specialist routing | Propose + orchestrate, never force-apply infra changes |
| DevOps Specialist (AI) | Runs diagnostics and remediation proposals | Create remediation plan + GitOps PR only |
| FinOps Specialist (AI) | Detects waste, rightsizing opportunities, cost-risk tradeoffs | Create optimization plan + GitOps PR only |
| Incident Commander (Human) | Owns bridge, prioritization, and business communication | Approve/reject AI actions; can pause automation |
| Resolver Teams (Human) | Platform, app, DB, network, security execution | Execute manual steps and validate restoration |
| Executive Stakeholders (Human) | Business impact and status alignment | Escalation recipients for Sev-1/Sev-2 |

## Incident lifecycle (AI + human gates)

### 1) Detect and classify

- Input sources: watcher runs, health probes, cost anomalies, deployment drift.
- AI assigns severity based on impact + blast radius:
  - `SEV-1`: Customer-facing outage / critical data path broken.
  - `SEV-2`: Major degradation, partial customer impact.
  - `SEV-3`: Non-critical degradation, workaround exists.
  - `SEV-4`: Informational / preventive action.
- AI creates incident ID and starts timeline logging.

### 2) Bridge orchestration

- For `SEV-1`/`SEV-2`, AI opens a bridge channel/thread and posts:
  - incident summary,
  - current hypothesis,
  - impacted services,
  - next update time.
- AI invites on-call responders by domain (platform/app/data/network/security).
- Human Incident Commander confirms or adjusts participants.

### 3) Task governance and execution

- AI generates a task list with owner, deadline, and dependency links.
- Task state machine: `new -> in_progress -> blocked -> done`.
- AI posts status updates at fixed cadence by severity:
  - `SEV-1`: every 10 min
  - `SEV-2`: every 15 min
  - `SEV-3`: every 30 min
- All cluster/config changes are GitOps PR based; no direct force changes in prod.

### 4) Approval and escalation policy

- AI can auto-run diagnostics in all environments.
- AI can auto-propose remediations in all environments.
- AI can auto-apply only in `dev` when policy permits; `staging` and `prod` require human approval.
- Escalation triggers:
  - `SEV-1` unresolved for 15 min -> page incident commander + platform lead.
  - `SEV-2` unresolved for 30 min -> page service owner.
  - SLA breach risk > 80% for current window -> escalate to management channel.
  - Two failed remediation attempts -> lock further auto-actions until manual approval.

### 5) Resolution and closure

- Closure criteria:
  - service SLO recovered,
  - error rate and latency back to threshold,
  - no active customer impact,
  - approved by Incident Commander.
- AI marks incident resolved and schedules PIR drafting task.

## Environment-by-environment rollout plan

## Phase A — dev (prove orchestration safety)

### Objectives

- Validate bridge automation, task assignment, and approval workflow.
- Validate AI diagnostics and PR generation quality.
- Validate incident timeline and PIR draft output quality.

### Controls

- Auto-diagnostics: enabled.
- Auto-remediation execution: allowed only for low-risk changes.
- Mandatory human approval for: namespace/network/security policy changes.

### Exit criteria to promote to staging

- Minimum 5 incident simulations and 2 real incidents handled.
- 0 unauthorized prod-impacting actions.
- PIR drafts acceptable without major rewrite in >=80% of incidents.
- MTTR improvement vs baseline >=15%.

## Phase B — staging (prove production-like behavior)

### Objectives

- Validate cross-functional orchestration under production-like load.
- Validate escalation timing and SLA/OLA triggers.
- Validate rollback quality from AI-proposed changes.

### Controls

- Auto-diagnostics: enabled.
- Auto-remediation execution: disabled by default.
- All change PRs require human approval + staging verification.

### Exit criteria to promote to prod

- 100% successful execution of escalation rules in drills.
- No high-risk false positives in 14 consecutive days.
- Recovery plan quality approved by incident commander and platform owner.

## Phase C — prod (human-authorized AI operations)

### Objectives

- Reduce MTTR while preserving strict governance.
- Keep executive communication timely and accurate.
- Ensure all incident changes remain auditable through GitOps.

### Controls

- Auto-diagnostics: enabled.
- Auto-remediation execution: disabled unless explicit emergency policy is invoked.
- Incident commander approval required before any mitigation that changes runtime behavior.

### Steady-state guardrails

- Every Sev-1 action must include explicit human ack in incident timeline.
- AI escalation cannot be muted for Sev-1/Sev-2 incidents.
- After-action review required within 24 hours for Sev-1, 48 hours for Sev-2.

## Automated documentation standards

For every incident, AI must produce:

1. Real-time timeline log (timestamped decisions, actions, and outcomes).
2. Executive summary draft (impact, duration, customer effect, mitigation, next steps).
3. PIR draft with:
   - root cause hypothesis and evidence,
   - contributing factors,
   - what worked / what failed,
   - preventive actions with owner and due date.

All documents must reference incident ID and GitOps PR links.

## 24/7 human-in-the-loop authority

Human operators retain final authority to:

- pause automation,
- reject or modify AI action plans,
- force escalation to additional responders,
- override AI severity classification,
- require manual execution for any step.

Any override must be logged by AI with reason code and operator identity.

## AI development liaison loop

After each Sev-1/Sev-2 incident:

1. Incident Commander and AI development team review gaps.
2. Convert gaps into backlog items (policy, prompt, diagnostics, integration).
3. Prioritize by expected MTTR reduction and risk reduction.
4. Track improvement across the next 30 days.

## Performance engineering KPIs

Track weekly and by environment:

- MTTR (median, P90)
- MTTD
- Escalation precision (useful escalations / total escalations)
- Change success rate for AI-proposed remediations
- Rollback rate
- PIR draft acceptance rate without major edits
- Incident recurrence rate (same failure mode within 30 days)

Promotion to the next environment is blocked if KPI quality regresses against baseline.

## Governance rules that must not be violated

- One environment active for rollout at a time (`dev` -> `staging` -> `prod`).
- No secrets in git.
- No direct manual hotfixes in prod without post-facto GitOps PR.
- Every incident action must be traceable to timeline + PR + owner.
