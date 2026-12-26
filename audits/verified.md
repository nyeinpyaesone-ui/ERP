# Verified findings — ERP SOLUTION (phase 4 QA)

## Summary: 1 critical (fixed, pending CI evidence) · 12 major (fixed, pending CI evidence) · 14 minor (fixed, pending CI evidence)

Scope: branch `opencode/workspace` vs `origin/main`, checked against the live tree at
`.ship/context/5750ab6f9a0a/4-qa.yml` (commit `c5a19efc`, worktree dirty). Every kept
finding below was re-read in the current source and has a concrete repro/condition.
No tests, linters, builds, migrations, dev servers or containers were executed (host
policy: GitHub Actions only). No secret values are reproduced.

## Phase 5 fix status (fix applied, CI evidence pending)

| ID | Finding | Fix applied | Gate predicate |
|----|---------|-------------|----------------|
| CRIT-1 | Backups never taken / restore broken / tarball leaks secrets | `backup.sh`, `restore.sh`, `lib.sh`, `install.sh` rewritten (no `-p` override, `erp_load_env`, dump-fail-nonzero, `.env*`/`ssl/` tarball exclusion, active-color restart, scheduled backup/restore drill) | pending CI |
| MAJ-1 | `purchase_orders.py`/`transaction_service.py` unimportable / async DB API | five ORM models added, sync `Session` port, router mounted with `require_permission`, tz-aware UTC | pending CI |
| MAJ-2 | Migration 009 five tables, no ORM models → autogenerate `DROP TABLE` | models added matching 009; `check_009_models.py` drift check wired into CI quality | pending CI |
| MAJ-3 | `TenancyMiddleware` unregistered / crashes on sync `get_db` / trusts headers | `middleware/tenancy.py` deleted; tenant resolved from authenticated principal; no reader of `X-Tenant-ID` | pending CI |
| MAJ-4 | `purchase_orders.py` hardcoded user / `tenant_id=None` into NOT NULL | real auth + `require_permission`, non-null tenant check (403), segregation of duties, Decimal money | pending CI |
| MAJ-5 | Deploy secrets repository-scoped → exfiltration risk | `configure-github-actions.sh` environment-scopes SSH/PAT/host secrets; `config` job reads only non-secret `*_CONFIGURED` flags; `production` env requires reviewer | pending CI |
| MAJ-6 | Deploy accepts any `v*` tag, no provenance/reviewer | semver tag regex, `merge-base --is-ancestor origin/main`, successful `main` CI run check, bootstrapper refuses production without reviewer | pending CI |
| MAJ-7 | Token-revocation denylist latches fail-open | `token_store.py` bounded 5s backoff (no permanent latch), refresh/logout fail-closed 503 when denylist unavailable | pending CI |
| MAJ-8 | Multi-arch publishing lacks QEMU | `docker/setup-qemu-action` added to `docker-backend`, `docker-frontend`, and `publish-images` jobs | pending CI |
| MAJ-9 | Compose forwards only a handful of Settings | `docker-compose.prod.yml` forwards all documented Settings keys for backend/backend-green; `check_compose_settings.py` enforced in CI quality | pending CI |
| MAJ-10 | No CI rollback path / tag overwrite | `rollback_production` input, `rollback-production` job, `publish-images` refuses to overwrite existing release tag | pending CI |
| MAJ-11 | No production monitoring/alerting | `monitoring.yml` probes `/health`+`/ready` every 15 min calling `notify.sh`; deploy jobs notify on success/failure | pending CI |
| MAJ-12 | Installer renders TLS block for wrong domain before cert | cert obtained/reused before `ssl.conf` render; `api.${domain}` + `app.${domain}` TLS/redirect blocks; verify exits non-zero on `/health` failure | pending CI |

Each finding keeps its `where:`/`repro:`/`fix:` block below; the "Fix applied" column summarizes the phase-5 change. Verification is by GitHub Actions only — nothing here is claimed passed until a real CI run reports green.

---

## Critical

### [CRITICAL] Database backups are never taken, restore docs cannot work, and the backup tarball leaks prod secrets/TLS keys   (raised by: devops)
- where: `scripts/backup.sh:26,57-65,95`; `scripts/deploy-blue-green.sh:128,145,284`; `docs/BACKUP_RESTORE.md:123,127,134,165-179,185-195,201,211,227,230`; `scripts/backup.sh:28,31-32,46-52,67`; `install.sh` (no backup cron/timer; only a help line at `:532`)
- repro:
  - Deploy path invokes Compose with `--env-file … -f /opt/erp-solution/docker-compose.prod.yml` and no `-p`, so Compose derives project name `erp-solution`. `backup.sh` queries `docker compose -p "${ENVIRONMENT}-blue" … ps postgres` (`production-blue`/`staging-blue`), which filters by project label and matches nothing → prints `! PostgreSQL not running, database backup skipped`, writes `database.skipped`, and exits 0 with `Backup Complete!`. No SQL dump is ever produced.
  - Every restore command in `docs/BACKUP_RESTORE.md` uses `-p production-blue`, so it fails against the actual project.
  - The tarball command `tar -czf … /opt/erp-solution` excludes only `.git/node_modules/venv/__pycache__/*.pyc` (`backup.sh:46-52`), so `source_code.tar.gz` includes `.env.production`/`.env.staging` and `ssl/live/*/privkey.pem`, contradicting `:67`.
  - `backup.sh:28` hardcodes `.env.production` even for the `staging` argument and `source`s it as shell (contrary to `scripts/lib.sh:236-264` `erp_load_env`).
- fix: remove `-p "${PROJECT_NAME}"` or export one project name used by deploy/backup/docs; fail non-zero when a running stack yields no dump; select env file by environment argument with `erp_load_env`; exclude `.env*` and `ssl/` from the tarball; `chmod 700` backups; install a scheduled backup + restore drill (`scripts/restore.sh`).

---

## Major

### [MAJOR] Branch-modified `purchase_orders.py` / `transaction_service.py` cannot be imported and target an async DB API that does not exist   (raised by: backend)
- where: `backend/app/routers/purchase_orders.py:9`, `backend/app/services/transaction_service.py:9`; `backend/app/models.py` (no `Vendor`/`PurchaseOrder`/`PurchaseOrderItem`/`POApproval`/`TransactionLog` class — only `Tenant` added at `:21-41`); `purchase_orders.py:6,79`; `transaction_service.py:7,19-31`; `backend/app/database.py:31,35-40` (sync `SessionLocal`/`get_db`); `backend/app/main.py:42-64` (router not mounted)
- repro: `python -c "import app.routers.purchase_orders"` → `ImportError: cannot import name 'POApproval' from 'app.models'`; `python -c "import app.services.transaction_service"` → `ImportError: cannot import name 'TransactionLog' from 'app.models'`. If fixed and mounted, FastAPI passes the sync `Session` from `get_db` into `AsyncSession` code → `TypeError: object Session can't be used in 'await' expression` / `async with db.begin()` unsupported. Nothing imports either module, so the suite stays green.
- fix: either delete both modules (and their migration tables, next finding) or add the five ORM models, port both modules to the sync `Session` API, mount the router with `require_permission`, and test it. Replace naive `datetime.utcnow()` at `transaction_service.py:78` with tz-aware UTC.

### [MAJOR] Migration 009 creates five tables with no ORM models — next autogenerate proposes `DROP TABLE`   (raised by: backend)
- where: `backend/alembic/versions/009_add_tenancy_support.py:58-83,86-128,131-146,149-164,167-196` vs `backend/app/models.py:21-41`; `backend/alembic/env.py:24,53`; `docs/DATABASE_MIGRATIONS.md:9`
- repro: apply 009, run documented `alembic revision --autogenerate -m "next change"`. Alembic sees `vendors`, `purchase_orders`, `purchase_order_items`, `po_approvals`, `transaction_logs` in the DB but not in `Base.metadata`, so the generated script contains `op.drop_table('purchase_orders') … op.drop_table('transaction_logs')` (plus spurious `ix_tenants_id` because `models.py:24` sets `index=True` while 009 creates no such index).
- fix: add the five models matching 009, or remove those five tables from 009 keeping only `tenants` + `users.tenant_id`; align `Tenant.id` index; add an autogenerate-empty-diff drift check to CI.

### [MAJOR] `TenancyMiddleware` is never registered; if wired it crashes on sync `get_db` and trusts unauthenticated client headers   (raised by: backend)
- where: `backend/app/middleware/tenancy.py:9-104`; `backend/app/main.py:101-110` (only Observability + CORS middleware added; `Tenancy` appears nowhere else in `backend/app`); `tenancy.py:75,93` (`async for db in get_db():` over sync `get_db()` in `backend/app/database.py:35-40`); `tenancy.py:26-28,68-84` (trusts raw `X-Tenant-ID`, matches `X-API-Key` against public `Tenant.subdomain`, parses `127.0.0.1` as subdomain `127`); `tenancy.py:32-36,51-54` raises `HTTPException` from `BaseHTTPMiddleware.dispatch`; `models.py:48` (`User.tenant_id` nullable); no reader of `request.state.tenant_id`
- repro: today `Host: acme.example.com` requests are unaffected — tenancy is not enforced anywhere. After `app.add_middleware(TenancyMiddleware)`, a request with `Host: acme.example.com` reaches `async for db in get_db()` → `TypeError: 'async for' requires an object with __aiter__ method, got generator` → converted to 500; a request with `X-Tenant-ID: 2` is accepted from any unauthenticated caller; `X-API-Key: acme` is accepted because it equals the public subdomain.
- fix: do not register as written. Resolve tenant from the authenticated principal (JWT claim or hashed API key in DB), reject tenant mismatches instead of trusting `X-Tenant-ID`, iterate the sync session correctly (`for db in get_db()` or explicit `SessionLocal`), return `JSONResponse` from `dispatch`, and add isolation tests.

### [MAJOR] `purchase_orders.py` authenticates as a hardcoded user and writes `tenant_id = None` into a NOT NULL column   (raised by: backend)
- where: `backend/app/routers/purchase_orders.py:73-75,141,171-172,232-234` (`Depends(lambda: User(id=1, …))`), `:93-95`, `:152`, `:238`; `backend/app/models.py:48`; `backend/alembic/versions/009_add_tenancy_support.py:89` (`purchase_orders.tenant_id` NOT NULL)
- repro (once import/mount is fixed): `POST /api/v1/purchase-orders/` unauthenticated creates `PurchaseOrder(tenant_id=None, …)` → `IntegrityError: null value in column "tenant_id" violates not-null constraint` → 500. `POST /{po_id}/approve` runs as `User(id=1)` for anonymous callers; `check_segregation_of_duties` is never called. `GET /` filters `WHERE tenant_id = NULL` (zero rows); `GET /{po_id}` returns 403 for every existing PO because `po.tenant_id != None`.
- fix: use the real auth dependency + `require_permission` catalogue entry, require non-null `current_user.tenant_id` (401/403), call `check_segregation_of_duties`, and use `Decimal` for money amounts.

### [MAJOR] Deploy secrets are repository-scoped, so any writable branch can exfiltrate production/staging SSH keys   (raised by: security)
- where: `.github/workflows/ci.yml:14-29` (`workflow_dispatch`), `:76-88` (`config` reads `PRODUCTION_SSH_PRIVATE_KEY`, `STAGING_SSH_PRIVATE_KEY`, hosts/users, PATs), `:728`; `docs/GITHUB_SECRETS.md:45` ("must currently be repository-level Actions secrets"); `scripts/configure-github-actions.sh:134-141` (`set_secret_file` repo-level)
- repro: a collaborator with push access edits `.github/workflows/ci.yml` on a branch to add a step echoing/curling `${{ secrets.PRODUCTION_SSH_PRIVATE_KEY }}` and runs `gh workflow run ci.yml --ref <branch>` (the workflow file is taken from the dispatched ref). Repository secrets are available to that run; the `environment: production` gate does not protect repository-scoped secrets. The attacker obtains the production deploy key.
- fix: store `STAGING_*`/`PRODUCTION_*` as environment secrets referenced only in jobs declaring `environment: staging|production`; replace the `config` presence check with non-secret repository variable flags; add required reviewers on `production`.

### [MAJOR] Production deploy accepts any `v*` tag with no provenance check and no configured reviewer   (raised by: security)
- where: `.github/workflows/ci.yml:686-690`, `:716-724` (regex `^v[0-9A-Za-z][0-9A-Za-z._-]{0,127}$` accepts `v1`, `vtest`), `:691`; `scripts/configure-github-actions.sh:150-153` (only a tag `v*` ref policy, comment says reviewer protection configured separately); `docs/GITHUB_SECRETS.md:188-196`; `CONSTITUTION.md:22`
- repro: a writer creates tag `v1` on an unreviewed branch commit and dispatches CI on that tag with `deploy_production=true`. Docker jobs build from that commit, Trivy scans those images, and `deploy-production` ships them; no ancestry/review check and no required reviewer blocks it by default.
- fix: enforce a semver tag regex, assert `git merge-base --is-ancestor "$GITHUB_SHA" origin/main` + a successful `main` CI run, and have the bootstrapper refuse production until the `production` environment has a required reviewer.

### [MAJOR] Token-revocation denylist latches fail-open for the whole process lifetime   (raised by: security)
- where: `backend/app/services/token_store.py:17-37,59-69` (`_disabled = True` permanently after one error; `is_revoked` then returns `False`), callers `backend/app/auth.py:74-76`, `backend/app/routers/auth.py:118-124,133-154`; new tests lock it in: `backend/app/tests/unit/test_token_store.py:29-42,54-62,77-84`; TTLs `backend/app/config.py:31-32`
- repro: one transient Redis error (restart/failover/network blip) flips `_disabled = True`. Thereafter `logout` returns HTTP 200 `{"revoked": false}` and the access token stays valid on `/auth/me` until `exp` (default 1440 min); `/auth/refresh` rotates without denylisting the spent refresh `jti`, so a stolen refresh token remains replayable for 7 days. No retry/backoff/reset exists.
- fix: add backoff/retry (e.g. `_disabled_until = monotonic() + backoff`) instead of a permanent latch; make refresh fail closed (503) when the denylist is unavailable; surface logout revocation failure.

### [MAJOR] Multi-arch image publishing has no QEMU setup and will fail on the first real release   (raised by: devops)
- where: `.github/workflows/ci.yml:340-347` (comment claims QEMU comes from setup-buildx), `:354` / `:419` (`platforms: linux/amd64,linux/arm64` when `can_push=true`), while both jobs only use `docker/setup-buildx-action` (`:333`, `:398`); only `ghcr-publish.yml:47-48` uses `docker/setup-qemu-action`
- repro: with `DOCKER_USER` + both `DOCKER_PAT_*` set, a push/dispatch to `main`/`v*` sets `can_push=true`, builds the arm64 stage without a QEMU/binfmt handler → `RUN pip install …` / `RUN npm ci …` fails with exec format error / missing handler, blocking `docker-backend`/`docker-frontend` and both deploy jobs. All prior runs had `can_push=false` (single-arch `load`), so this path is untested.
- fix: add SHA-pinned `docker/setup-qemu-action` before `setup-buildx-action` in both jobs (same pin as `ghcr-publish.yml:48`), or drop `linux/arm64`; prove with one dispatch publish.

### [MAJOR] Production Compose never forwards the documented Settings, so Stripe/SMTP/token TTL config is silently ignored   (raised by: devops)
- where: `docker-compose.prod.yml:47-53` and `:78-84` (whitelist only `DATABASE_URL`, `REDIS_URL`, `SECRET_KEY`, `ENVIRONMENT`, `OLLAMA_BASE_URL`, `CORS_ORIGINS`; no `env_file:`); `scripts/lib.sh:184-191` (`--env-file` only interpolates Compose vars); `backend/app/config.py:30-32,63-84`; `.env.production.template:20-52`; `install.sh:229-256` writes `/opt/erp-solution/.env.production`
- repro: deploy with filled `.env.production`. `docker compose --env-file .env.production -f docker-compose.prod.yml exec backend env | grep -E 'STRIPE|SMTP|ACCESS_TOKEN'` is empty; `POST /api/v1/payments/create-intent` returns 400 (`backend/app/routers/payments.py:31-32`); SMTP defaults to empty; `ACCESS_TOKEN_EXPIRE_MINUTES` falls back to 1440 (24 h) instead of the template's 30.
- fix: add `env_file:` to backend/backend-green (parameterised per environment) or forward every `Settings` key; add a CI check that every template key is forwarded or explicitly compose-only.

### [MAJOR] Production has no CI rollback path, and the only workaround rebuilds and overwrites the immutable tag   (raised by: devops)
- where: `.github/workflows/ci.yml:26-29` (rollback input described as staging-only), `:602-610` (staging validation), `:682-777` (deploy-production has no rollback handling and always runs `scripts/deploy-blue-green.sh production "$VERSION"` at `:775`); `:302-309,375-383` tags `sha-*`/`v*`/`latest`; `:348-359,413-424` push them
- repro: production rollback via Actions has no supported path; dispatching `gh workflow run ci.yml --ref v1.2.2 -f deploy_production=true` re-runs builds and re-pushes `sha-<oldsha>` and `v1.2.2`, overwriting the artifact with a non-byte-identical rebuild (unpinned pip/setuptools/wheel `backend/Dockerfile:56-59`; `apk upgrade` `backend/frontend-react/Dockerfile:24`).
- fix: add a validated `rollback_production` input that calls `deploy-blue-green.sh production "$VERSION" --rollback` without rebuilding; make `docker-*` refuse to overwrite an existing tag.

### [MAJOR] Nothing monitors or alerts in production (no uptime probe, no error monitor, no notification channel)   (raised by: devops)
- where: `.github/workflows/` (no `schedule:` except `codeql.yml:19-20`); `scripts/notify.sh` never called (only self + `AGENTS PROFILE/TOOLS.md:79`); `deploy-blue-green.sh` returns status only to the shell; `ci.yml:663-680,778-794` only update GitHub Deployment status; `GET /metrics` (`backend/app/main.py:115-120`) un-scraped; no Prometheus/Alertmanager in `docker-compose.prod.yml`; backup failure silent (`scripts/backup.sh:62-65,95`)
- repro: stop the backend or break `/ready` on the deployed host → no workflow/monitor calls `/health` or `/ready`; no alert reaches Slack/Discord/email; operators learn from users. A failed backup also exits 0 silently.
- fix: scheduled workflow probing `/health` and `/ready` calling `notify.sh`/webhook on failure; call `notify.sh` on deploy success/failure; alert on backup failure; optionally ship Prometheus + Alertmanager scraping `backend:8000/metrics`.

### [MAJOR] Installer renders a TLS block for the wrong domain before the certificate exists, so nginx cannot start on a fresh host and the installer still reports success   (raised by: devops)
- where: `install.sh:596` (`prepare_nginx_config "${DOMAIN}"`), `:284` (`erp_render_ssl_conf "${domain}"`), `:600` (`start_application` before `:601` `obtain_ssl`); `scripts/lib.sh:588-608` (`server_name ${domain}`, cert `/etc/nginx/ssl/live/${domain}/fullchain.pem`); `install.sh:381,418-425` issues cert only for `api.${domain}`/`app.${domain}` into `ssl/live/api.${domain}/`; `install.sh:448-471` verify re-renders for `api.${domain}` with `erp_reload_nginx … || true`; `:489-494,605-608` only warns and prints `installation complete`
- repro: on a fresh host, `prepare_nginx_config "${DOMAIN}"` writes `ssl.conf` referencing `/etc/nginx/ssl/live/<base>/fullchain.pem`, which does not exist. `start_application` starts `erp-nginx` with that config → nginx exits with `cannot load certificate ".../<base>/fullchain.pem"`. The cert is only later issued for `api.<base>`; verify's reload is best-effort and success path still ends exit 0 quoting `https://app.<base>` while the proxy is not serving HTTPS. Re-running on a live host overwrites the working `api.<base>` config. On the happy path, `app.<base>` has no TLS server block (falls to `default_server` on :80, plain HTTP).
- fix: obtain/reuse the cert before rendering `ssl.conf` and starting nginx; render for `api.${domain}` consistently in every call site; add an `app.${domain}` TLS/redirect block; make `verify_deployment` exit non-zero when `/health` is unreachable.

---

## Minor

### [MINOR] `ignore-unfixed: true` removes unfixed CRITICAL/HIGH findings from the SARIF upload too   (raised by: backend)
- where: `.github/workflows/ci.yml:483-487,503-507` (`ignore-unfixed: true`, `exit-code: '1'`, `format: sarif`)
- repro: an image contains a CRITICAL CVE with no fixed version. Trivy filters it out of report generation, so it is absent from `trivy-*.sarif` uploads and the job passes — visibility lost, not just the exit gate relaxed.
- fix: run a full scan (no `ignore-unfixed`) for SARIF upload and suppress only for the failure gate, or record an owner-approved risk decision.

### [MINOR] Dockerfile assertions hardcode `python3.11` paths, so a base-image bump silently disables them   (raised by: backend)
- where: `backend/Dockerfile:53-55,61`
- repro: bump `FROM python:3.11-slim` to `python:3.12-slim`. The cleanup `if [ -d /usr/local/lib/python3.11/ensurepip/_bundled ]` is false and `Path(...3.11...).glob()` returns `[]`, so both the deletion and assertion pass vacuously while the 3.12 bundled wheel remains.
- fix: derive paths via `sysconfig`/`sys.version_info` or `find /usr/local/lib -path '*/ensurepip/_bundled/setuptools-*.whl'`.

### [MINOR] Knowledge text-search fallback ignores `difficulty` and has unordered `LIMIT`; new tests miss it   (raised by: backend)
- where: `backend/app/knowledge/service.py:59-73` vs embedding path `:34-38`; `backend/app/tests/unit/test_knowledge_service.py:86-117`
- repro: `await KnowledgeService(db).search(KnowledgeQuery(query="tax", difficulty="advanced", limit=2))` with `embedding_model=None` emits SQL with no `difficulty` predicate and `LIMIT :limit` with no `ORDER BY` → returns beginner rows in arbitrary order. `limit` is unclamped (`service.py:11`). Service currently has no router caller, so impact is prospective.
- fix: add `AND difficulty = :difficulty` + deterministic `ORDER BY`, clamp `limit`, and add a fallback test passing `difficulty`.

### [MINOR] Pre-commit gitleaks hook requires a Go toolchain on every developer host   (raised by: backend)
- where: `.pre-commit-config.yaml:10-14` (`repo: gitleaks/gitleaks`, `rev: v8.30.1`, `id: gitleaks`); upstream `v8.30.1` `.pre-commit-hooks.yaml` defines `gitleaks` with `language: golang` (verified from upstream file; `gitleaks-system` exists)
- repro: a developer without `go` runs `pre-commit install && pre-commit run --all-files` → hook environment build fails, so the local secret gate never runs.
- fix: use `gitleaks-system` (documenting the binary prerequisite) or a `language: system` wrapper/container.

### [MINOR] Duplicated `mockRejectedValue` branch in `AuthContext.test.jsx`   (raised by: backend)
- where: `backend/frontend-react/src/contexts/AuthContext.test.jsx:72-77`
- repro: both `if (registration)` and `else` call `api.post.mockRejectedValue(error)`; only `credentials.full_name = 'Alex'` differs. No runtime failure; redundant branch obscures the parametrised difference.
- fix: move `api.post.mockRejectedValue(error)` above the `if`.

### [MINOR] Deploy jobs extract scripts into a predictable `/tmp/erp-deploy-<run_id>` on the target host   (raised by: security)
- where: `.github/workflows/ci.yml:630-656` (staging), `:750-775` (production) (`mkdir -p '${DEPLOY_TMP}'`, `tar -xzf - -C '${DEPLOY_TMP}'`, then `install … scripts/deploy-blue-green.sh`)
- repro: a local account on the target host pre-creates or symlinks `/tmp/erp-deploy-<run_id>` (run IDs are sequential). The workflow extracts into it and installs attacker-supplied `deploy-blue-green.sh` over the real script, which runs on the next line as the deploy user. Requires an existing local account.
- fix: use remote `mktemp -d` + `chmod 700`, or pipe files directly to `install` over SSH.

### [MINOR] Backend runtime image ships `curl`, `wget`, `psql`, `redis-cli`   (raised by: security)
- where: `backend/Dockerfile:38-41` (`postgresql-client redis-tools curl wget`)
- repro: after any compromise of the running backend process, the attacker has `psql`/`redis-cli`/`curl` preinstalled alongside `DATABASE_URL`/`REDIS_URL` from the environment for exfiltration/pivoting. Containers only run entrypoint/alembic/uvicorn; healthcheck uses `wget` (`docker-compose.prod.yml:55,86`) so it needs replacing when removed.
- fix: drop those packages and replace the Compose healthcheck with a Python probe against `/ready`.

### [MINOR] Base images and build-time package installs are unpinned (non-reproducible builds)   (raised by: security, devops — merged)
- where: `backend/Dockerfile:18,34` (`python:3.11-slim`), `:56-59` (`pip>=26.2.0`, `setuptools>=84.1.0`, `wheel>=0.46.2`), `:22-26` unversioned apt; `backend/frontend-react/Dockerfile:10,22,24` (`node:24-alpine`, `nginx:alpine`, `apk upgrade --no-cache`); `backend/Dockerfile:31` no `--require-hashes`
- repro: rebuilding the same commit on a later date resolves newer OS packages/wheels, producing a different digest, so "promote one immutable artifact" and rollback-by-rebuild do not reproduce the original image.
- fix: pin base images by digest, exact-version pip/setuptools/wheel, drop `apk upgrade` in favor of rebuilt base digests, add hashes/`--require-hashes`.

### [MINOR] Images are pushed and `:latest` moved before the Trivy gate runs   (raised by: devops)
- where: `.github/workflows/ci.yml:348-359,413-424` (push, tags include `latest` on default branch) vs gate in `security` job `:535-545`
- repro: a push/dispatch with `can_push=true` publishes `sha-*`, `v*` and `latest` from `docker-backend`/`docker-frontend`; if the later `security` job fails on HIGH/CRITICAL, deploy is blocked but the vulnerable image is already in the registry and `latest` moved.
- fix: build/load without pushing, scan, then push in a job that `needs: [security]`; never move `:latest` before the gate passes.

### [MINOR] Ops docs contradict the code and link to three nonexistent documents   (raised by: devops)
- where: `AGENTS.md:83` (Trivy "advisory") vs `ci.yml:535-545` (job fails); `docs/BLUE_GREEN_DEPLOYMENT.md:132-134` (`/api/v1/health`,`/api/v1/ready`) vs `scripts/deploy-blue-green.sh:193-206` (`/health`,`/ready`); `docs/BLUE_GREEN_DEPLOYMENT.md:122,183-185,262` (`.previous_version`) vs `deploy-blue-green.sh:20-21` (`.active_version`/`.active_color`); links to `docs/DISASTER_RECOVERY.md`, `docs/OPERATIONS_RUNBOOK.md`, `docs/MONITORING_ALERTING.md` from `BLUE_GREEN_DEPLOYMENT.md:301-302`, `SSL_CERTIFICATES.md:393`, `END_USER_INSTALL.md:487` — all three files absent from `docs/`.
- repro: an on-call operator following the runbook hits dead links, wrong smoke endpoints, and inspects `.previous_version`, which is never written.
- fix: correct Trivy wording, align endpoints/state-file names, and either create the runbook/monitoring/DR docs or drop the links.

### [MINOR] Dependabot does not watch images in the root Compose files it claims to cover   (raised by: devops, security — merged)
- where: `.github/dependabot.yml:71-99` only `docker` entries for `/backend` and `/backend/frontend-react`, while comment `:72-73` cites `postgres:15-alpine`; `docker-compose.prod.yml:4,25,142,131` (`postgres:15-alpine`, `redis:7-alpine`, `nginx:alpine`, `ollama/ollama:0.9.6`) live in `/` with no `docker-compose`/`docker` entry
- repro: Dependabot never opens PRs for root Compose base images; they stay on their initial tags.
- fix: add `package-ecosystem: "docker-compose"` (or `docker`) with `directory: "/"`.

### [MINOR] GitHub Actions bootstrapper defaults `DOCKER_USER` to a personal Docker Hub namespace   (raised by: devops)
- where: `scripts/configure-github-actions.sh:92` (`DOCKER_USER="${DOCKER_USER:-powerrangeranikg}"`), `:138`; same namespace in `docs/BLUE_GREEN_DEPLOYMENT.md:286`, `docs/END_USER_INSTALL.md:190,458`, `docs/GITHUB_SECRETS.md:23-24`
- repro: pressing Enter at the prompt sets repository variable `DOCKER_USER=powerrangeranikg`, contradicting the stated "no personal-account fallback" contract (`AGENTS.md`) and pushing images to that namespace.
- fix: remove the default, fail on empty input, replace docs occurrences with a placeholder.

### [MINOR] Layout always renders "User" because it reads `user.name` while the API returns `full_name`   (raised by: [verifier-discovered])
- where: `backend/frontend-react/src/components/Layout.jsx:131,139,143,163` (`user?.name`); `backend/app/schemas/auth.py:20-28` (`UserResponse.full_name`, no `name`); `backend/app/routers/auth.py:98-102` (`"user": user` serialized via `Token.user: UserResponse`); `backend/frontend-react/src/components/Layout.test.jsx:14,29,47,64` mocks `{ name: 'Alex' }`, hiding the mismatch
- repro: log in via `/api/v1/auth/login`; `AuthContext.login` stores `res.data.user` (`{id, email, full_name, role, ...}`). Every Layout label (`Open user menu for User`, avatar initial `U`, menu name) falls back to `"User"` instead of the user's name. Tests pass only because they mock the wrong field.
- fix: read `user?.full_name` in Layout (or normalize the DTO) and update `Layout.test.jsx` to mock `full_name`.

### [MINOR] Global Search result cards read fields the API never returns and offer no result click-through   (raised by: acceptance grading)
- where: `backend/frontend-react/src/pages/Search.jsx:91-115,134-140` (`result.type`, `result.id`, `result.description`/`email`/`phone`); `backend/app/services/search_service.py:247-259` (returns `entity_type`, `entity_id`, `content_preview`); `backend/frontend-react/src/hooks/useSearch.js` (`/search/` GET)
- repro: index any entity (e.g. `SearchService.index_entity("contact", 1, "Acme", "primary contact")`), open `/search` and type `Acme`. The API returns `{entity_type, entity_id, content_preview, ...}`; cards key on `undefined-undefined`, render a fallback `Untitled` title, an empty type badge, and `No description`, and no result has a link/click handler to a detail view.
- fix: align the result card with the API shape (or add a stable web DTO in the router), render `entity_type`/`content_preview`, and add a real navigation path or remove the implied click affordance; add a Search UI test with populated results.

---

## Dropped / merged ledger

- **Merged duplicate:** "Dependabot does not watch root Compose images" — reported identically by `security` and `devops`; kept once.
- **Merged duplicate:** "Unpinned base images / non-reproducible image builds" — reported by `security` and `devops` with the same root cause; kept once.
- **Dropped as fabricated:** 0.
- **Dropped as unverified:** 0.
- **Note:** `devops.md` summary said "6 major" but enumerated 5 major headers; all 5 are kept as major above (count corrected, no item lost).
- **Promoted from a note:** the `Layout.jsx` `user?.name` vs `full_name` mismatch was listed only under `security.md` "Notes"; verified as a real UI defect and added above as `[verifier-discovered]`.
