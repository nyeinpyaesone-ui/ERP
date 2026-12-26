# OSS / Reuse Scan (Codebase-Module Decision)

## Constraint / evidence quality
- External web research unavailable (`websearch` billing 402; `webfetch`/direct HTTP unavailable). This scan uses `gh search repos` snapshots (captured in `research/raw/gh-search-snapshots.txt`) + local code facts.
- Conclusion is **codebase-grounded**: how to evolve *this* repo's modules, and where adopting external OSS would mean a product pivot.

## Candidates considered (from gh search snapshots)

| Candidate | Signal (snapshot) | License/stack (known generally) | Fit to this codebase | Verdict |
|---|---:|---|---|---|
| ERPNext / Frappe (`frappe/erpnext`) | ~42.5k stars | GPLv3, Python/Frappe framework | Strong ERP breadth, but would replace current FastAPI/SQLAlchemy/React architecture entirely | **Do not adopt as base**; use as feature/reference benchmark only |
| Odoo (`odoo/odoo`) | very large ecosystem | LGPL/commercial mix, Python | Full-suite ERP; heavy, different module system/runtime | **Do not adopt** (violates anti-goals/scope) |
| Dolibarr (`Dolibarr/dolibarr`) | large OSS ERP/CRM | GPLv3, PHP | Mature SMB ERP but different stack; migration cost dominates | **Do not adopt** |
| IDURAR ERP/CRM | ~9k stars | Node/React | Closer stack to frontend but different backend/domain model; not a drop-in module | **Reference only** |
| aureuserp / other Laravel ERPs | ~12.5k stars | PHP/Laravel | Stack mismatch | **Do not adopt** |
| Medusa / Saleor (commerce OSS) | common alternatives | Node/Python | Relevant only if e-commerce becomes core; current repo has no real commerce module | **Defer** |
| Keycloak / Authentik (IAM) | mature OSS | Java/Go | Could replace custom auth/RBAC later, but adds ops complexity now | **Defer/fork-later option** |
| n8n / Temporal (workflow) | mature OSS | TS/Go | Useful if workflows become mission-critical; current workflows module is small | **Defer** |

## Build-vs-adopt-vs-fork (by area)

| Area | Recommendation | Why (evidence) |
|---|---|---|
| Core ERP domain modules (CRM/HR/Inventory/Finance/Projects/PO) | **Build / harden in-repo** | Already exist in code and match current FastAPI+React stack; replacing with ERPNext/Odoo is a rewrite/pivot, not a module decision. |
| RBAC/permissions | **Build (continue)**, keep catalogue as source of truth | Catalogue + permission service + tests already exist; main gap is enforcement coverage, not missing OSS. |
| Auth/session | **Build now; revisit Keycloak later** | Auth/JWT/refresh already implemented; current blocker is hardening, not identity-platform features. |
| Search | **Build/lightweight now (Postgres FTS) or defer** | `search_service` exists; ES/Redis infra not in compose/CI. Avoid adding ES until justified. |
| LLM/AI | **Build thin adapter layer in-repo** | `llm_service` exists; keep provider-agnostic boundary. No dominant OSS "AI ERP" standard in snapshots. |
| Payments (Stripe) | **Adopt SDK (already) + harden** | Stripe SDK already used; needs idempotency/RBAC/ops hardening, not replacement. |
| Workflow engine | **Defer adoption** | Current module small; adopt n8n/Temporal only after core MVP acceptance. |
| Full ERP platform replacement | **Do not adopt/fork** | Would discard current code and violate "stabilize/harden" roadmap. |

## Reinvention risks / watch-outs
- Do **not** reinvent auth crypto/session primitives (already using established libs); do harden policy/enforcement.
- Do **not** build a custom workflow engine if workflows become complex; adopt n8n/Temporal then.
- Do **not** add Elasticsearch/K8s/control-plane components before core MVP acceptance (roadmap says later).
- The real reinvention risk here is **product-scope reinvention**: trying to match ERPNext/Odoo breadth before core hardening.

## Verdict
**Build-and-harden (modular monolith) for core modules; selectively adopt OSS only at the edges when a module becomes mission-critical.** No full-platform OSS adoption is justified for this repo's current direction.
