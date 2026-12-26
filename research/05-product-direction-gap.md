# 05 — Product Direction vs Current Module Reality

## Declared direction (source: POSITIONING.md / ROADMAP.md)

### Positioning (phase-0 draft)
- Problem: SMBs run disconnected tools for CRM/HR/inventory/finance/manufacturing/POS/e-commerce.
- ICP: operations-heavy SMBs (retail/POS, distribution, light manufacturing).
- Category: AI-powered open-source ERP platform (web PWA + mobile, self-hostable).
- Differentiators claimed: 12 integrated modules, AI layer (RAG/agents/LLM/forecast), web PWA + Expo mobile, EN+MY locales, open-source MIT, Docker Compose + blue-green CI/CD.
- Anti-goals: not enterprise suite replacement, not multi-region SaaS control plane, not custom dev shop.

### Roadmap (verbatim structure from `ROADMAP.md`)
- **Current Status:** v1.0.0 (Released) — "12 modules, 275 files, full CI/CD, production deployment ready" (historical claim; not re-verified here).
- **Next (from phase-4 QA minor triage):** checklist of remaining minors (Trivy `ignore-unfixed` SARIF/failure gate, hardcoded `python3.11` Dockerfile assertion paths, 9 further verified minors in `audits/verified.md`); other items already checked off in phase 5.
- **Versioned features:** v1.1.0 Enhanced AI Features (demand forecasting, NL query, automated reports, anomaly detection, Thai/Vietnamese locales); v1.2.0 Mobile & Offline; v1.3.0 Enterprise Features (advanced RBAC, audit logging, export/import, multi-currency, BI); v2.0.0 Platform Scale (microservices, GraphQL, real-time collaboration, plugins, white-label).
- **Backlog:** blockchain, IoT, voice, AR/VR inventory, carbon tracking.
- `ROADMAP.md` does **not** mention issues #33-#51 or an explicit "core hardening now" phase; that framing comes from the open GitHub issue backlog below, not from the roadmap file.

### Open backlog signal (gh issues snapshot)
- Open issues include #33 "ERP Core MVP — Production Hardening..." and P0-01..P0-18 (#34-#51) covering scope freeze, structure, env config, schema/migrations, auth/RBAC hardening, customer/product/inventory/order management, atomic order-inventory tx, audit trail, API contract, validation, tests, QA/UAT, staging, release.
- Also open: PR #215 (ship QA verification) and dependency bumps.

## Current code reality (facts)
- Broad module surface already exists in code: CRM/HR/Inventory/Finance/Projects/Purchase Orders/Documents/Reports/Analytics/Workflows/Integrations/Payments/Search/LLM/AI/Permissions/Admin/WebSocket/Health + React pages for most.
- The open GitHub issue backlog (#33-#51) asks for ERP Core MVP production hardening and functional acceptance, indicating the *core* is not yet acceptance-hardened. This implies breadth > hardened depth, independent of the v1.0.0 "Released" claim in `ROADMAP.md`.
- Platform direction is partly realized: Docker Compose + CI + blue-green scripts exist; K8s scaffold exists but not wired (matches the POSITIONING anti-goal of not being Kubernetes-first).
- Mobile exists but not CI-built; locales claimed in positioning need verification (not measured here).

## Gap analysis (inference)

| Direction claim | Code evidence | Gap / risk |
|---|---|---|
| "12 integrated modules" | Many routers/pages/models exist | Integration depth/acceptance unclear; P0 issues still open. |
| "AI-powered (RAG/agents/LLM/forecast)" | LLM/AI/Search/Forecast models/services/routes exist | Maturity/governance unclear; permission coverage uneven on llm/search. |
| "Stable core ERP CRUD + RBAC" | CRUD routers + RBAC catalogue/tests exist | Some sensitive surfaces lack visible permission guards; tenancy enforcement unclear. |
| "Production-ready deploy" | Compose, entrypoint migrations+seed, CI, blue-green scripts exist | Owner infra/secrets/hosts still blocking real provision/deploy (MEMORY). |
| "Mobile app" | `mobile/` exists | Not in CI, no app.json noted; product readiness unknown. |
| "EN + MY locales" | Claimed in positioning | Not verified in this scan; risk of over-claim. |

## Strategic tension
- The repo contains a wide "platform vision" surface while the backlog asks for "ERP Core MVP hardening". Continuing breadth-first feature expansion increases risk of shallow, insecure, or un-verifiable modules.
- For a solo/small-owner project, the highest-leverage path is to define a minimal core module set, harden it end-to-end (schema, RBAC, tests, CI, deploy), then expand.

## Evidence confidence
- High: code structure, mounts, models, CI/workflow presence, open issue list.
- Medium: inferred maturity from grep-level permission signals and absence of named tests.
- Low: external market/user-demand claims (web research unavailable); locale/mobile readiness.
