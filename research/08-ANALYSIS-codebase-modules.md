# 08 — ANALYSIS: Codebase Modules (Capstone)

## Objective
Research target: **codebase of modules** (owner request). Produce an evidence-based view of what modules exist, how mature/boundary-safe they appear, where drift/risk concentrates, and what strategy to follow next — without implementing code changes.

## Evidence base (facts)
- Repo/product: `ERP SOLUTION` (FastAPI + SQLAlchemy + Alembic backend; Vite/React PWA frontend; Expo mobile; Docker/CI). Sources: `AGENTS.md`, `README`-adjacent docs, code.
- Backend shape: single FastAPI app (`backend/app/main.py`) with **22 mounted routers**; **45 SQLAlchemy models** in one `backend/app/models.py`; Alembic **001→009**; RBAC catalogue in `backend/app/permissions_catalogue.py`; permission checks in `backend/app/services/permissions.py`.
- Frontend shape: `backend/frontend-react/` (JSX only) with 19 page components, shared axios client (`src/api/axios.js`, plus `fetch` streaming in `AIChat.jsx`), `RequireRole` route guard, 8 test files.
- Platform: 7 GitHub workflows; CI includes gitleaks, ruff+black, pytest+coverage (PG service), frontend eslint/vitest/build, image build+Trivy, gated deploy. Host constraint: no local Docker/venv here; Actions is verification source.
- Product intent: POSITIONING claims 12 integrated modules + AI + mobile + EN/MY + self-host deploy. ROADMAP.md marks v1.0.0 released and lists versioned AI/mobile/enterprise/scale features plus phase-4 QA minor triage; separately, GitHub issues #33-#51 (ERP Core MVP — Production Hardening, P0-01..P0-18) remain open.
- OSS landscape snapshot (`gh search`, limited): ERPNext/Odoo/Dolibarr dominate full-ERP OSS but are stack/product pivots; no dominant OSS "AI ERP" standard.

## Synthesis

### What the codebase is (fact)
A **modular monolith** ERP platform with broad module surface area:
- Core business: CRM, HR, Inventory, Finance, Projects, Purchase Orders, Documents, Reporting/Analytics.
- Platform/support: Auth, RBAC/Permissions, Admin, Search, Workflows, Integrations, WebSocket, Health/Metrics.
- AI/advanced: AI chat, LLM manager/service, Forecast model, Search indexing/query.
- Commerce/payments: Stripe payment intent/webhook.
- Delivery surfaces: web PWA (real), mobile Expo (present), k8s scaffold (not wired).

### Strengths (evidence-backed)
1. **Clear module map exists in code** — router mounts, model names, and page routes line up by domain (`research/01-module-inventory.md`).
2. **RBAC foundation is real** — catalogue + permission service + consistency/RBAC tests + many routers use `require_permission` (CRM/HR/Inventory/Finance/Projects/PO/Documents/Reports/Analytics/Integrations/Permissions/AI show refs).
3. **Operational baseline exists** — CI gate, migration chain, container entrypoint runs migrations+seed, blue-green deploy scripts, pinned-action supply-chain posture (per AGENTS/MEMORY).
4. **Frontend API discipline** — single shared axios client with auth/401 handling; enforced by `single-client.test.js`.

### Risks / gaps (fact + inference)

| # | Risk | Evidence | Severity |
|---|---|---|---|
| R1 | **Permission enforcement uneven** | No `require_permission` refs detected in `llm.py`, `search.py`, `payments.py`, `workflows.py`, `admin.py`, `websocket.py` (grep signal). | High |
| R2 | **Breadth ahead of hardened core** | Many modules exist, but P0 MVP hardening issues #34-#51 / #33 are open. | High |
| R3 | **Financial/webhook correctness gap** | `payments.py` notes repeated Stripe events not deduplicated; no perm refs. | High |
| R4 | **Auth model drift (frontend vs backend)** | Frontend `RequireRole` checks legacy `user.role`; backend has catalogue RBAC. | Medium |
| R5 | **Tenancy incomplete / unclear** | `Tenant` model + migration 009 exist; cross-module enforcement not proven by scan. | Medium |
| R6 | **Monolith concentration** | All 45 models in one file; router-per-domain but shared DB/schema coupling. | Medium |
| R7 | **Mobile/locale claims exceed verified surface** | Mobile not in CI/no app.json noted; EN/MY claim unverified. | Medium |
| R8 | **Operational deploy blocked by owner infra** | MEMORY: deploy secrets/hosts/known_hosts/domain vars missing; phase 7 blocked. | Medium (external) |
| R9 | **Large AI/search surface** | `llm.py` 839 lines + `llm_service.py` 634 + `search_service.py` 495; cost/abuse/governance risk. | Medium |

### Module maturity view (inference, for planning)

- **Harden-next (core MVP):** auth/RBAC, CRM, inventory, finance/invoices, orders/purchase flow, audit/activity, migrations, CI/deploy contract.
- **Usable-but-review:** HR, projects, documents, reports/analytics, integrations (guarded but depth/acceptance unknown).
- **High-risk/unproven for production-critical:** llm, search, payments, workflows, websocket, admin (guard/idem/test gaps).
- **Scaffold/parked:** mobile, k8s, broad "12-module" expansion.

## Recommended strategy

### Strategy (recommended): "Core-first hardening, edge modules gated"

1. **Freeze scope to ERP Core MVP** (align with issues #33-#51) and treat other modules as "present but non-critical" until hardened.
2. **Security/correctness pass before feature expansion**: close R1/R3/R4 first for exposed surfaces (payments/webhooks, llm/search/admin/workflows/ws) — add RBAC guards, idempotency, and tests.
3. **Define module contracts** per domain: required permissions, owner role, data invariants, API contract tests, and migration safety.
4. **Keep modular monolith**; do not split services/repos now. Use module boundaries (router+service+model+tests+catalogue entry) as the unit of work.
5. **Defer platform pivots** (K8s, ES, workflow engine, ERPNext/Odoo adoption, mobile-first) until core acceptance + deploy path are proven.
6. **Make CI the only acceptance gate** (already policy) and add module-focused tests for P0 flows.

### Why not alternatives
- **Full-platform OSS adoption (ERPNext/Odoo/Dolibarr):** high-star but stack/product pivot; discards existing code and conflicts with the POSITIONING anti-goals and the open MVP hardening backlog. (`research/oss-scan.md`)
- **Breadth-first feature build:** increases surface area faster than RBAC/tests/ops can support; current backlog already signals hardening debt.
- **Microservice split now:** premature; current pain is boundary/governance, not independent scaling.

## Decision / verdict
- **OSS verdict:** build-and-harden in-repo; selectively adopt edge OSS later (Keycloak/n8n/Temporal) only when justified. No full ERP base replacement.
- **Architecture verdict:** keep modular monolith; enforce module contracts.
- **Product verdict:** prioritize ERP Core MVP hardening over new module breadth.

## Open questions for owner (approval required before Spec)

1. **Scope:** Is the next target strictly ERP Core MVP (issues #33-#51, P0-01..P0-18), or do you want to include AI/Search/LLM/mobile in the same release?
2. **Production-critical modules:** Which of `llm`, `search`, `payments`, `workflows`, `integrations`, `websocket`, `admin` must be production-ready now vs explicitly disabled/hidden?
3. **Tenancy:** Is single-tenant the intended v1 mode, or must Tenant isolation be enforced before MVP sign-off? (Tenant model/migration exists.)
4. **Mobile:** Is `mobile/` active this cycle? If yes, what's the minimum ship surface; if no, should it be marked parked?
5. **Payments:** Is Stripe live-money processing in MVP scope? If yes, webhook idempotency + RBAC + audit become release blockers.
6. **Locales:** POSITIONING claims EN + MY — is Myanmar localization required for MVP acceptance?
7. **Deploy path:** Confirm Docker Compose blue-green via GitHub Actions remains the only supported production path; keep `infra/k8s/` deferred?
8. **Data model evolution:** Can we continue with single `models.py` for MVP hardening, or do you want a controlled split by domain during this cycle?

## Exit condition (Phase 1 gate)
- Capstone + grounded plan + OSS verdict are produced.
- **Blocked on owner sign-off:** do not start Spec/implementation until owner answers open questions and approves the strategy.
