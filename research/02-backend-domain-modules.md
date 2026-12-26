# 02 — Backend Domain Modules (Maturity / Boundary Signals)

## Method
- Read router/service/model code and tests layout. No runtime behavior claims beyond what code/tests/docs state.
- Maturity labels are **inference** from visible evidence (guards, tests, size, integration deps), not a formal audit.

## Module boundary map

### A. Identity / access (core platform)
- **Routers:** `auth.py` (220), `permissions.py` (546), `admin.py` (120), `jev_intercept.py` (67), `health*.py`.
- **Services:** `permissions.py` (210), `token_store.py` (90), `activity_log.py` (30), `jev_intercept.py` (335).
- **Models:** User, Role, Permission, RolePermission, UserRole, FieldPermission, DataPolicy, Tenant, ActivityLog, Setting, Notification.
- **Signals:** RBAC catalogue exists (`permissions_catalogue.py`) and is tested by consistency tests (`test_permission_consistency.py`, `test_rbac_seed.py`); auth router has refresh/logout semantics and denylist. `permissions` router is large (management surface).
- **Risks / gaps (evidence-based):** `admin.py` has no `require_permission` refs (grep signal). `Tenant` model exists but tenancy enforcement across modules is not established by this scan (needs targeted verification). Token store fail-open on Redis outage is documented in AGENTS (availability > revocation in degraded mode).

### B. Core ERP business domains (CRUD-heavy)
- **CRM** (`crm.py`, 470, 18 perm refs) — Company/Contact/Deal. Strongest guard signal.
- **HR** (`hr.py`, 287, 9) — Department/Employee.
- **Inventory** (`inventory.py`, 339, 9) — Product/InventoryMovement.
- **Finance** (`finance.py`, 282, 7) — Invoice/InvoiceItem/Payment.
- **Projects** (`projects.py`, 170, 9) — Project/Task.
- **Procurement** (`purchase_orders.py`, 276, 5) — Vendor/PurchaseOrder/POApproval.
- **Documents** (`documents.py`, 204, 5).
- **Reports/Analytics** (`reports.py` 151 / `analytics.py` 155, guarded).
- **Integrations** (`integrations.py`, 138, 7).

**Maturity inference:** these modules have the expected ERP shape (models + routers + permission refs). Depth appears uneven (CRM largest; others moderate). Business-rule completeness (e.g., stock reservation/atomic order-inventory, period close, approvals) cannot be confirmed by grep; open issues #34-#51 indicate MVP hardening is still planned.

### C. AI / LLM / Search (high surface area)
- **Routers:** `llm.py` (839, 0 perm refs), `ai.py` (263, 4), `search.py` (323, 0).
- **Services:** `llm_service.py` (634), `search_service.py` (495).
- **Models:** LLMModel, AIConversation, AIMessage, LLMUsage, AIPromptTemplate, SearchIndex/SearchQuery/SearchSuggestion.
- **Signals:** functionally rich surfaces (model mgmt, conversations, search indexing/query/analytics). `search` uses `get_current_user`; `llm`/`search` show no `require_permission` refs.
- **Risks:** large unaudited-by-catalogue surface (authn may exist but RBAC granularity unclear). LLM/search are cost/latency/external-dependency sensitive; no local runtime evidence here. Needs explicit threat/permission review before production-critical classification.

### D. Payments / webhooks / realtime / workflows
- **Payments** (`payments.py`, 117, 0 perm refs): Stripe integration; webhook verifies signature when secret configured; creates Payment/updates Invoice on success event. No idempotency/dedupe noted in code comment (`"repeated events are not deduplicated"`).
- **Workflows** (`workflows.py`, 165, 0 perm refs): Workflow/Step/Execution models present.
- **Websocket** (`websocket.py`, 142, 0 perm refs): realtime channel.
- **Risk:** payment/webhook path is financially sensitive; missing permission refs + stated non-dedupe behavior means it should be treated cautiously for production.

### E. Observability / platform
- `health.py` / `health_root.py`: liveness/readiness endpoints.
- `main.py`: observability middleware + `/metrics` endpoint, CORS, static mount, Jev interceptor opt-in.
- `entrypoint.sh` (container): waits for Postgres/Redis, runs `alembic upgrade head`, seeds defaults, then starts app.

## Test surface (evidence)
- Backend test files: 23 (`backend/app/tests/*`, including `unit/*`).
- Notable tests present by name: auth, rbac_seed, permission_consistency, app_wiring, finance, inventory, documents, jev_intercept, lists, async_webhooks, knowledge_service, health, finance_reporting.
- Inference: there is meaningful regression coverage around auth/RBAC/wiring and some domains, but coverage is not uniform across all modules (no visible dedicated tests named for crm/hr/projects/purchase_orders/llm/search/payments/workflows routers). CI historically green per memory (not re-run locally).

## Boundary/architecture observations
- **Modular monolith:** one FastAPI app, one DB, one models file, router-per-domain. Good for a small team; coupling risk concentrates in `models.py` and shared DB.
- **Permission model split:** catalogue-driven RBAC exists, but enforcement is per-router (manual). Router grep signal shows uneven adoption.
- **Migrations:** linear 001→009 chain; includes RBAC/search/RBAC-audit/tenancy reconciliation steps (names imply iterative hardening).
- **Single-service dependency pattern:** LLM/search/payment logic mostly inside app process except external providers (Stripe/Ollama/Redis/Postgres).

## Hotspots to confirm before new module work
1. Permission enforcement coverage for `llm`, `search`, `payments`, `workflows`, `admin`, `websocket`.
2. Stripe webhook idempotency / replay safety (code comment says not deduped).
3. Tenant isolation semantics (Tenant model exists; enforcement path unclear).
4. Order/inventory atomicity (open issues #41/#43/#42).
5. `admin` router purpose/safety (no permission refs).
