# ERP SOLUTION — Research Dossier (Codebase Modules)

Research run started 2026-12-26. **Goal: gather, NOT implement.** Capture evidence
and design a strategy; implementation happens only after owner sign-off.

Target (owner request): `@ship-research target obj: codebase of modules` — module-level
inventory, boundaries, maturity, risks, and a grounded next-step plan for this repo.

## Files
- `01-module-inventory.md` — backend/frontend/mobile/infra module map from code (facts)
- `02-backend-domain-modules.md` — router/service/model/permission coupling and maturity signals
- `03-frontend-surface-modules.md` — pages, routing, API client, test surface
- `04-platform-ci-deploy.md` — compose/CI/deploy/host constraints and operational reality
- `05-product-direction-gap.md` — POSITIONING/ROADMAP intent vs current codebase modules
- `oss-scan.md` — ★ reuse/adopt/fork verdict for module/platform choices (codebase-grounded)
- `08-ANALYSIS-codebase-modules.md` — ★ CAPSTONE: synthesis + recommended strategy + open questions
- `10-execution-plan-grounded.md` — ★ plan grounded in the real repo/stack
- `raw/` — raw command outputs / API snapshots (kept out of context packs)

## Method notes
- Evidence sources: local source of truth (code, configs, workflows, docs), `gh` API (`gh api`/`gh issue list`/`gh search repos`) for repo metadata and issue backlog, and ship state files (`.ship/state.yml`, `POSITIONING.md`, `ROADMAP.md`, `CONSTITUTION.md`).
- External web research (`websearch`/`webfetch`/direct HTTP) was unavailable in this environment (websearch billing 402; curl/webfetch to GitHub failed). Market/competitor signals are therefore limited to `gh search` snapshots + repo evidence; facts are labeled and low-confidence where external primary sources were not reachable.
- No code or product behavior changed; no tests/builds run locally (host constraint). Existing CI evidence referenced from `AGENTS PROFILE/MEMORY.md` / `gh` history only.
- Raw dumps (if any) stored under `research/raw/`; synthesized findings are in numbered strands.

## Status
- [x] Module inventory
- [x] Backend domain module analysis
- [x] Frontend surface module analysis
- [x] Platform/CI/deploy analysis
- [x] Product-direction gap analysis
- [x] OSS reuse scan (build-vs-adopt-vs-fork verdict)
- [ ] SEO / go-to-market strategy (N/A — no marketing surface in scope; target is codebase modules)
- [x] ★ Capstone analysis + strategy (with open questions for owner)
- [x] ★ Grounded execution plan
- [ ] ⛔ Owner approved strategy — THEN and only then, exit to Spec

## Open questions for the owner
1. Which module scope is the next release target: "ERP Core MVP hardening" (issues #34-#51 / #33) or the broader 12-module roadmap in `ROADMAP.md`?
2. Should `llm`/`ai`/`search`/`payments`/`integrations`/`workflows` be treated as production-critical now, or explicitly deferred behind feature flags until permission/auth/operational gaps are closed?
3. Is the `mobile/` Expo app an active product surface for this cycle, or parked? (No app.json / not in CI.)
4. Should tenancy/RBAC hardening (Tenant model + reconcile migrations exist) be finished before adding new business modules?
5. Do we keep the current deploy contract (Docker Compose blue-green via GitHub Actions, host-provisioned separately) as the only supported production path, or is Kubernetes (`infra/k8s/`) intended to become real?
