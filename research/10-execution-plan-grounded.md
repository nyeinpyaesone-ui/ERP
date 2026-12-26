# 10 — Execution Plan (Grounded in Repo/Stack)

## Grounding
- Stack: FastAPI + SQLAlchemy + Alembic + Pytest (backend), Vite/React JSX + Vitest (frontend), Docker Compose, GitHub Actions.
- Source-of-truth files: `backend/app/main.py` (ROUTER_MOUNTS), `backend/app/models.py`, `backend/app/permissions_catalogue.py`, `backend/app/services/permissions.py`, `backend/frontend-react/src/App.jsx`, `backend/frontend-react/src/api/axios.js`, `.github/workflows/ci.yml`, `scripts/deploy-blue-green.sh`.
- Constraints: no local Docker/venv on this host; verify via GitHub Actions. Do not hand-edit ship gate/state files.

## Planning principle
Execute as **module-contract hardening slices**. Each slice must include: permission/catalogue alignment, backend tests, frontend contract check (if touched), migration safety (if schema), and CI evidence.

## Phase A — Scope lock (owner + docs only)
1. Confirm MVP module list (map to issues #33-#51).
2. Mark non-MVP modules as `active` / `admin-only` / `hidden` / `parked` (llm, search, payments, workflows, websocket, mobile, k8s).
3. Record decision in `progress.md` / planning docs (no behavior change).
**Exit:** written scope matrix approved by owner.

## Phase B — Security/correctness baseline (highest risk)
Targets (evidence): `llm.py`, `search.py`, `payments.py`, `workflows.py`, `admin.py`, `websocket.py`.

For each target:
- Add/confirm `require_permission` (or explicit documented public/technical exception) using `permissions_catalogue.py` entries.
- Add router tests proving 401/403/200 behavior.
- Keep `test_permission_consistency.py` green.
- Payments specifically: add idempotency/dedupe for Stripe webhook events (Invoice/Payment update path) + replay test.
**Files likely touched:** `backend/app/routers/*.py`, `backend/app/permissions_catalogue.py`, `backend/app/tests/*`, maybe `models.py` + alembic migration for idempotency key.
**Exit:** CI green; no unaudited production-critical endpoint.

## Phase C — Core ERP MVP hardening (P0 flow)
Prioritize by open issues #34-#51:
- C1 Auth/RBAC hardening (#38): align frontend `RequireRole` with backend permission model (or document legacy-role boundary).
- C2 Customer/Product/Inventory/Order flows (#39-#43): validate CRUD + status transitions + atomic stock/order transaction.
- C3 Audit trail (#44) for critical mutations (use/extend `activity_log`).
- C4 API contract/validation (#45/#46): consistent schemas/errors/pagination.
- C5 Migration hardening (#37) for real PG path (CI already runs upgrade head; preserve chain 001→009+).
**Exit:** P0 acceptance tests for selected flows pass in CI.

## Phase D — Frontend contract alignment
- Keep `src/api/axios.js` as the shared client for pages/contexts (no direct `axios` imports or per-page `API_URL`); keep `single-client.test.js`. Preserve `AIChat.jsx`'s `fetch` streaming exception.
- Add page-level tests for core MVP pages (CRM/Inventory/Finance/Login/Dashboard) before expanding AI/admin pages.
- Ensure route visibility matches backend RBAC decisions (avoid legacy-role-only drift).
**Exit:** vitest + build green; no hidden-but-callable / visible-but-forbidden UX mismatch for MVP modules.

## Phase E — Platform/deploy confidence
- Keep CI as source of truth; do not add local-only gates.
- Resolve deploy blockers only with owner-provided secrets/hosts (SSH keys, known_hosts, domains) — do not invent.
- Keep Docker Compose blue-green as production path; leave `infra/k8s/` deferred unless owner reprioritizes.
- Add/confirm observability smoke checks in deploy workflow/runbook.
**Exit:** staging deploy reproducible on owner-provisioned host; production remains gated.

## Verification matrix (per slice)

| Slice type | Required evidence |
|---|---|
| Backend router/service | `pytest` relevant tests + permission consistency + ruff/black (via CI) |
| Schema/migration | Alembic chain valid; `upgrade head` on PG service in CI |
| Frontend page/client | vitest + eslint + vite build (CI) |
| Security-sensitive | targeted negative tests (401/403/replay/invalid signature) |
| Deploy/config | workflow run URL/log evidence; no secret values |

## Suggested PR slicing (small, reviewable)
1. PR-A: scope matrix + docs only.
2. PR-B1: RBAC guards/tests for `payments` + webhook idempotency.
3. PR-B2: RBAC guards/tests for `llm`/`search`/`workflows`/`admin`/`websocket` (split if large).
4. PR-C1: core order/inventory atomicity + tests.
5. PR-C2: frontend role/permission alignment for MVP pages.
6. PR-D: deploy/ops docs + CI evidence hardening.

## Do-not-do list
- No full OSS ERP replacement/pivot.
- No K8s/ES/microservice expansion before MVP hardening.
- No local runtime verification claims without Actions run.
- No new module breadth without module contract (perms/tests/migration notes).
