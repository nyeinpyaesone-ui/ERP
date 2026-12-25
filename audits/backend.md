# Backend code audit — ERP SOLUTION (phase 4 QA expert panel)

Scope: branch `opencode/workspace` vs `origin/main` at head `76fd2130` — the 13
`changed_files` from `.ship/context/5750ab6f9a0a/4-qa.yml`
(`backend/Dockerfile`, `backend/frontend-react/Dockerfile`, `.github/dependabot.yml`,
`.github/workflows/ci.yml`, `README.md`, `progress.md`, the 6 test files and
`vitest.config.ts`) plus the other backend code files the branch changes
(`backend/app/models.py`, `backend/app/middleware/{tenancy,observability}.py`,
`backend/app/routers/purchase_orders.py`, `backend/app/services/transaction_service.py`,
`backend/app/services/__init__.py`, `backend/alembic/versions/009_add_tenancy_support.py`
& the removed `005_add_tenancy_support.py`, `backend/alembic/pre_checks/check_database.py`,
`backend/app/tests/test_rbac_seed.py`, `backend/requirements.txt`,
`.pre-commit-config.yaml`) and the minimal surrounding code those files depend on.

No tests/linters/builds/migrations were executed locally (host policy). CI state at
`76fd2130` was read from the GitHub check-runs API; `audits/security.md` covers the
security panel separately (its findings are not duplicated here, only cross-referenced).

## Summary: 0 critical · 4 major · 5 minor  (tests: pass in CI at 76fd2130 — Tests, Code Quality, Frontend Build, Secret Scan, both image builds and Security Scan `success`; Deploy jobs `skipped` by design; not re-run locally)

---

## Correctness (major)

### [MAJOR] Branch-modified `purchase_orders.py` / `transaction_service.py` cannot be imported, and use an async DB API the app does not have

- Where: `backend/app/routers/purchase_orders.py:9` (`from app.models import POApproval, PurchaseOrder, PurchaseOrderItem, User`), `backend/app/services/transaction_service.py:9` (`from app.models import TransactionLog`), `backend/app/models.py:21-41` (the only tenancy model added is `Tenant`; there is no `Vendor`, `PurchaseOrder`, `PurchaseOrderItem`, `POApproval` or `TransactionLog` class among the 40 models); `purchase_orders.py:6,79` (`AsyncSession`, `async with TransactionService.transaction(db)`), `transaction_service.py:7,19-31` (`AsyncSession`, `async with db.begin()`) vs `backend/app/database.py:31,35-40` (sync `sessionmaker`, sync generator `get_db`) and live routers such as `backend/app/routers/crm.py:117` (`db.query(...)`); `backend/app/main.py:42-64` `ROUTER_MOUNTS` and `backend/app/routers/__init__.py:4-24` do not include `purchase_orders`.
- Bug: the branch rewrote/edited both files (ruff formatting, `tenant_id` plumbing) but they import four model classes that do not exist, and they are written against SQLAlchemy `AsyncSession` while the whole backend uses a synchronous `Session` from `get_db`. Because nothing imports either module, the 297-test suite stays green and the breakage is invisible.
- Failure scenario:
  - `python -c "import app.routers.purchase_orders"` → `ImportError: cannot import name 'POApproval' from 'app.models'`.
  - `python -c "import app.services.transaction_service"` → `ImportError: cannot import name 'TransactionLog' from 'app.models'`.
  - If the models are added and the router is mounted via `ROUTER_MOUNTS`, the first request fails with `TypeError: object Session can't be used in 'await' expression` (FastAPI hands `get_db`'s sync `Session` to `AsyncSession`-typed code, and `async with db.begin()` raises `TypeError: 'SessionTransaction' object does not support the asynchronous context manager protocol`).
- Fix: pick one direction — (a) delete `app/routers/purchase_orders.py` + `app/services/transaction_service.py` and drop their tables from migration 009 (see next finding), or (b) add the missing ORM models, port both modules to the sync `Session` API (`db.query`, `with db.begin():`), mount the router with `require_permission`, and add endpoint tests. Also replace the naive `datetime.utcnow()` in `transaction_service.py:78` (repo convention: tz-aware UTC only).

### [MAJOR] Migration 009 creates 5 tables with no ORM models — the next `alembic revision --autogenerate` proposes `DROP TABLE` for all of them

- Where: `backend/alembic/versions/009_add_tenancy_support.py:58-83` (`vendors`), `:86-128` (`purchase_orders`), `:131-146` (`purchase_order_items`), `:149-164` (`po_approvals`), `:167-196` (`transaction_logs`) vs `backend/app/models.py:21-41` (only `Tenant` added); `backend/alembic/env.py:24,53` (`target_metadata = Base.metadata`, no `include_object` filter); autogenerate is the documented workflow (`docs/DATABASE_MIGRATIONS.md:9`, `DEPLOYMENT_GUIDE.md:263`).
- Bug: the renumbered tenancy migration recreates five domain tables whose SQLAlchemy models do not exist in `app/models.py`, so metadata and schema disagree in the destructive direction. (Related smaller drift: `Tenant.id` declares `index=True` at `models.py:24` but 009 `:46-51` creates no `ix_tenants_id`.)
- Failure scenario: deploy 009, then run the documented `alembic revision --autogenerate -m "next change"` against that database. Enable autogenerate: Alembic sees `vendors`, `purchase_orders`, `purchase_order_items`, `po_approvals`, `transaction_logs` in the DB but not in `Base.metadata`, so the generated script contains `op.drop_table('purchase_orders')` … `op.drop_table('transaction_logs')`. Applying it on an environment with PO/transaction-log rows destroys the data. The same run also emits a spurious `create_index('ix_tenants_id', 'tenants', ['id'])`.
- Fix: either add the five models to `app/models.py` matching 009 exactly, or remove those five `create_table`/`drop_table` blocks from 009 and keep only `tenants` + `users.tenant_id`. Remove `index=True` from `Tenant.id` (or create the index in 009). Add a drift guard (`alembic check` / autogenerate-empty-diff test) so future schema/metadata gaps fail CI instead of surfacing as data-loss migrations. Note the 005→009 renumber itself is a correct fix — `main` has duplicate `revision = '005'`, `down_revision = '004'` in both `005_add_tenancy_support.py` and `005_reconcile_permissions.py`, and `.ship/logs/3-build/alembic.log:3-11` shows a clean `001→009` chain.

### [MAJOR] `TenancyMiddleware` is never registered; if registered it crashes on the sync `get_db` and trusts unauthenticated client headers

- Where: `backend/app/middleware/tenancy.py:9-99`; `backend/app/main.py:101-110` (only `ObservabilityMiddleware` and `CORSMiddleware` are added; the string `Tenancy` appears nowhere outside `tenancy.py`); `tenancy.py:75,93` (`async for db in get_db():`) vs `backend/app/database.py:35-40` (sync generator `def get_db()`); `tenancy.py:26-28` (`request.state.tenant_id = int(tenant_id_header)`), `:68-84` (`validate_api_key` matches the header against `Tenant.subdomain`), `:14-15` (`subdomain = host.split(".")[0]`), `:32-36,51-54,82-84` (raises `HTTPException` inside `BaseHTTPMiddleware.dispatch`); `backend/app/models.py:48` (`User.tenant_id` nullable); no reader of `request.state.tenant_id` anywhere in `backend/app`.
- Bug: the tenancy feature added by this branch (Tenant model + 009 + middleware) is dead at runtime — `create_app()` never attaches the middleware and nothing consumes the tenant context, so tenant isolation does not exist on any mounted router. The middleware also contains three concrete defects that bite the moment it is wired:
  1. `async for db in get_db()` iterates a synchronous generator.
  2. It accepts `X-Tenant-ID` from any caller with no authentication, and treats the public tenant subdomain as an "API key" credential.
  3. Raising `HTTPException` from `BaseHTTPMiddleware.dispatch` bypasses FastAPI exception handlers (Starlette's `ServerErrorMiddleware` wraps user middleware), so intended 400/401/403 responses become 500s.
- Failure scenario:
  - Today: `GET /api/v1/crm/companies` with `Host: acme.example.com` and no tenant header succeeds exactly like any other host — tenancy is not enforced.
  - After `app.add_middleware(TenancyMiddleware)` is added: a request to `Host: acme.example.com` enters the subdomain branch at `:29-31` → `get_tenant_by_subdomain` → `async for db in get_db()` raises `TypeError: 'async for' requires an object with __aiter__ method, got generator` → caught by `except Exception` at `:61-66` → `HTTPException(500)` raised from middleware → plain 500 response (never FastAPI's JSON error). A request with `X-Tenant-ID: 2` skips all validation (`:26-28`) and sets `request.state.tenant_id = 2` for any caller, i.e. caller-chosen tenant; `127.0.0.1:8000` is parsed as subdomain `"127"` (`:14-15`); `validate_api_key` (`:76`) accepts `acme` (the public subdomain) as a valid API key.
- Fix: do not register this middleware as written. Resolve tenant from the authenticated principal (JWT claim or hashed API key stored in a DB column, not `Tenant.subdomain`), reject a header/token tenant mismatch instead of trusting `X-Tenant-ID`, use the sync `get_db` correctly (`for db in get_db():` with `finally`/`db.close()`, or an explicit session), return `JSONResponse` instead of raising `HTTPException` from `dispatch`, and add tests for tenant A vs tenant B isolation plus the missing-tenant path.

### [MAJOR] `purchase_orders.py` endpoints authenticate as a hardcoded user and write `tenant_id = None` into a NOT NULL column

- Where: `backend/app/routers/purchase_orders.py:73-75`, `:141`, `:171-172`, `:232-234` (`Depends(lambda: User(id=1, email="test@example.com"))`; the list endpoint also sets `tenant_id=1`), `:93-95` (`current_user.tenant_id if hasattr(current_user, "tenant_id") else 1`), `:152` (`if hasattr(current_user, "tenant_id") and po.tenant_id != current_user.tenant_id`), `:238` (`getattr(current_user, "tenant_id", 1)`); `backend/app/models.py:48`; `backend/alembic/versions/009_add_tenancy_support.py:89` (`purchase_orders.tenant_id` NOT NULL).
- Bug: the branch rewrote the tenant-isolation logic, but every endpoint bypasses authentication with a stub `User(id=1)` and the `hasattr` guard never selects the `1` fallback because `User.tenant_id` is a mapped column (always present, value `None` on the stub). The tenant filter therefore compares against `None`.
- Failure scenario (once the module is importable/runnable, see first finding):
  - `POST /api/v1/purchase-orders/` from any unauthenticated caller creates the PO with `tenant_id=None` → `IntegrityError: null value in column "tenant_id" violates not-null constraint` → 500.
  - `POST /api/v1/purchase-orders/{po_id}/approve` from an anonymous caller runs as `User(id=1)` and can approve/reject POs; the only duty check is `po.requester_id == 1` (`:185`, and `check_segregation_of_duties` at `:47-53` is never called).
  - `GET /api/v1/purchase-orders/` computes `tenant_id = getattr(stub, "tenant_id", 1)` → `None` → `WHERE tenant_id = NULL` matches zero rows.
  - `GET /api/v1/purchase-orders/{po_id}` compares `po.tenant_id != None` (`:152`) → 403 for every existing PO.
- Fix: replace the stub dependency with the real auth dependency plus a catalogue permission via `require_permission` (so `test_permission_consistency` covers it), require a non-null `current_user.tenant_id` (401/403 when absent) instead of `hasattr`/`1` fallbacks, filter all reads/writes by it, call `check_segregation_of_duties`, and use `Decimal` for money amounts (`:84-86`, `:119` currently sum `float`s).

---

## Cleanup / minor

### [MINOR] `ignore-unfixed: true` removes unfixed CRITICAL/HIGH findings from both the exit gate and the SARIF upload

- Where: `.github/workflows/ci.yml:483-487` (backend image) and `:503-507` (frontend image) — branch adds `ignore-unfixed: true` while keeping `exit-code: '1'`, `severity: CRITICAL,HIGH`, `format: sarif`.
- Bug: `ignore-unfixed` filters unfixed vulnerabilities out of Trivy's report entirely, not just out of the exit-code decision.
- Failure scenario: a shipped image contains a CRITICAL CVE with no fixed version (typical for base OS packages in `python:3.11-slim` / `nginx:alpine`). Before the change Security Scan failed and the SARIF entry appeared in code scanning; now the finding is absent from the SARIF upload too and the job is green — visibility lost, not just the build unblocked.
- Fix: keep a full scan (without `ignore-unfixed`) for the SARIF upload and only suppress unfixed findings in the failure gate, or record the accepted risk/policy decision with an owner and review date.

### [MINOR] Dockerfile assertions hardcode `python3.11` paths — a base-image Python bump silently disables them

- Where: `backend/Dockerfile:53-55` (`if [ -d /usr/local/lib/python3.11/ensurepip/_bundled ]`), `:61` (`Path("/usr/local/lib/python3.11/ensurepip/_bundled")`, `Path("/usr/local/lib/python3.11/site-packages/pip/_vendor/bom.cdx.json")`, `parsed >= (84, 1, 0)`).
- Bug: the cleanup/assert paths are pinned to `3.11`. `Path(...).glob()` on a nonexistent directory returns `[]` and `.exists()` returns `False`, so the assertions pass vacuously on a newer interpreter.
- Failure scenario: Dependabot (or a manual bump) moves `FROM python:3.11-slim` (`backend/Dockerfile:18,34`) to `python:3.12-slim`. The bundled `setuptools-*.whl` under `/usr/local/lib/python3.12/ensurepip/_bundled` is not deleted (the `if [ -d ...3.11 ]` is false), yet the `assert not bundled` line still passes because it inspects the nonexistent `3.11` path — the exact duplicate-setuptools condition the block exists to prevent slips into the image.
- Fix: derive the path from the interpreter (`python -c 'import sysconfig; print(sysconfig.get_paths()["purelib"])'`, or use `sys.version_info`), or search with `find /usr/local/lib -path '*/ensurepip/_bundled/setuptools-*.whl'` and assert on that result.

### [MINOR] Knowledge text-search fallback ignores `difficulty` and has unordered `LIMIT`; the new test does not cover it

- Where: `backend/app/knowledge/service.py:59-73` (fallback SQL filters only `is_published`/`ILIKE`/optional `category_id`, appends `LIMIT :limit` with no `ORDER BY` and never checks `query.difficulty`) vs the embedding path `:34-38`; new test `backend/app/tests/unit/test_knowledge_service.py:86-117` constructs `KnowledgeQuery(query="tax", category_id=7, limit=2)` with no `difficulty`; `KnowledgeQuery.limit` unbounded (`service.py:11`).
- Bug: pre-existing service defect, but the branch adds the only search tests and they give false coverage confidence: the fallback behaviour differs from the embedding path for both `difficulty` and row ordering.
- Failure scenario: `await KnowledgeService(db).search(KnowledgeQuery(query="tax", difficulty="advanced", limit=2))` with `embedding_model=None` runs a query with no difficulty predicate and returns `beginner` rows (and an arbitrary two rows because `LIMIT` has no `ORDER BY`). `limit=10_000` is also accepted unclamped. (Service currently has no router caller, per `audits/security.md` notes, so user impact is prospective.)
- Fix: add `AND difficulty = :difficulty` and a deterministic `ORDER BY` to the fallback, clamp `limit`, and extend `test_knowledge_service.py` with a fallback case passing `difficulty`.

### [MINOR] Added pre-commit gitleaks hook requires a Go toolchain on every developer host

- Where: `.pre-commit-config.yaml:10-14` (`repo: https://github.com/gitleaks/gitleaks`, `rev: v8.30.1`, `id: gitleaks`); upstream `gitleaks` v8.30.1 `.pre-commit-hooks.yaml` defines that hook with `language: golang`.
- Bug: pre-commit installs a `golang`-language hook by building it with the system `go` binary; it does not bootstrap Go.
- Failure scenario: a developer without Go runs `pre-commit install && pre-commit run --all-files` (the documented workflow) → hook environment creation fails (`go` not on PATH), so the local secret gate this file is supposed to provide never runs; `--no-verify` is then the only option, leaving only CI Gitleaks.
- Fix: use the upstream `gitleaks-system` hook (documenting `gitleaks` binary prerequisite) or wrap `gitleaks` in a local `language: system` hook / container, and note the Go prerequisite in the repo docs if `language: golang` is kept.

### [MINOR] Duplicated mock rejection in `AuthContext.test.jsx` if/else

- Where: `backend/frontend-react/src/contexts/AuthContext.test.jsx:72-77` — both branches call `api.post.mockRejectedValue(error)`; the registration branch only adds `credentials.full_name = 'Alex'`.
- Failure scenario: none at runtime (test passes); the redundant branch obscures which line differs between the two parametrised cases and can hide a future divergence when one branch is edited.
- Fix: move `api.post.mockRejectedValue(error)` above the `if`, keeping only `credentials.full_name = 'Alex'` inside the branch.

---

## Notes (checked, not findings)

- `vitest.config.ts:12` `fileParallelism: false` is valid for the pinned `vitest ^5.0.4` (`package.json:42`) and replaces the removed `poolOptions`; CI `Frontend Build` (vitest + lint + vite build) is green at `76fd2130`.
- `backend/requirements.txt:13` `SQLAlchemy==2.0.52` exists on PyPI; CI `Tests` green at `76fd2130`.
- `ci.yml:52-56` removal of the Gitleaks `with.args` is correct: `gitleaks/gitleaks-action@e0c47f4f…` (v3.0.0) `action.yml` declares no `inputs` at all, so the input was dead.
- `pip 26.2.0`, `setuptools 84.1.0`, `wheel 0.46.2` exist on PyPI; `Build Backend Image` is green at `76fd2130`, so the runtime Dockerfile's install+assert block succeeds at this head.
- `backend/app/middleware/observability.py` `from datetime import UTC` requires Python ≥3.11; runtime and CI are both 3.11 (`backend/Dockerfile:18,34`, `.github/workflows/ci.yml`), so no compatibility issue.
- `backend/app/services/__init__.py` (import order), `backend/alembic/pre_checks/check_database.py` (formatting), `backend/app/tests/test_rbac_seed.py` (`Tenant` added to `create_all` tables), the `import React` removals in the 4 frontend test files, `README.md` Node 24 badge and `Integrations.jsx` `Slack`→`Hash` icon are behaviour-neutral.
- `.github/dependabot.yml:71-100` root-Compose coverage gap and `backend/app/services/token_store.py:17-37` fail-open latch are already reported in `audits/security.md:118-130` and `:71-96`; not duplicated here.
- `auth`-stub/`async` issues in `purchase_orders.py` are latent until the module is mounted; the four major findings above are the ones that must be resolved (or the dead files/tables deleted) before tenancy can be considered implemented.
