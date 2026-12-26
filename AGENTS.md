# ERP SOLUTION — Agent Instructions

Repo facts for OpenCode sessions. `opencode.json` also loads
`AGENTS PROFILE/MEMORY.md` — that file owns live state/drift (verified counts,
open threads). Never duplicate state here; link instead.

## Repo map

- `backend/` — the only backend (FastAPI + SQLAlchemy + Alembic).
  - `backend/app/main.py` — `create_app()` factory + `ROUTER_MOUNTS` (22 mounts; the only router registry). Module-level `app = create_app()` for uvicorn.
  - `backend/app/models.py` — ALL SQLAlchemy models (45 classes). Never split without updating alembic/env.py imports.
  - `backend/app/permissions_catalogue.py` — single source of truth for resources/actions/role grants.
  - `backend/pytest.ini` — ACTIVE pytest config (pytest.ini beats `[tool.pytest.ini_options]` in pyproject).
  - Alembic chain: `backend/alembic/versions/` 001→009 (9 revisions).
- `backend/frontend-react/` — the ONLY real frontend (Vite 6 + React 18, JSX only; no tsconfig.json). Pages/contexts must not import `axios` directly or define a per-page `API_URL`; use the shared `src/api/axios` instance (token interceptor + 401 handling). `src/api/single-client.test.js` enforces those two checks; `AIChat.jsx` uses `fetch` for streaming (allowed by the test).
- `mobile/` — Expo app (tsconfig.json, no app.json); not built in CI.
- `infra/k8s/` — kustomize scaffold, not wired to CI; `infra/arc/` — optional ARC self-hosted runner scale-set (activation prerequisites under CI & deploy).
- Root `docker-compose.yml` is the real compose; `backend/docker-compose.yml` is nested and unused.
- Root `Makefile` (install/dev/build/test/clean/docker-up/down/push/status/lint/guard, plus `jev-detect`/`jev-intercept-start`/`jev-intercept-judge`/`jev-validate`).
- Micro-details: `.opencode/skills/` — `erp-backend`, `erp-frontend`, `erp-ops`, `jev-dynamic-detect`, `jev-intercept`, `pr-map-reduce` (can lag; code wins).
- Ship pipeline state: `.ship/state.yml` (phase/gate fields — never hand-edit) + `.ship/gates/` scorecards + `.ship/handoffs/`.

## Commands

Backend (cd `backend/`; on hosts that have a venv, activate it with `. venv/bin/activate`, not `source` — this host has none; see Gotchas):
- `pytest -q`
- `pytest app/tests/unit/test_auth.py -q` — single file
- `pytest app/tests -k permission -q` — single area
- `coverage run -m pytest -q && coverage report` — coverage floor 58 (backend/pyproject.toml `fail_under = 58`)
- `ruff check . && black --check .` — ruff/black enforced; mypy is advisory (not in requirements-dev.txt)
- `alembic upgrade head --sql` — offline chain check (001→009), no DB
- `alembic revision --autogenerate -m "..."` — env.py imports app.models
- `uvicorn app.main:app --reload` — from backend/ (main.py creates ./static relative to CWD)

Frontend (cd `backend/frontend-react`): `npm run dev`, `npm test`, `npm run lint` (0 errors; warnings tolerated), `npm run build`.

Repo: `make test`, `make lint`, `make guard`.

## Test/lint quirks

- Plain `pytest` does NOT collect coverage (no `--cov` in addopts); always `coverage run -m pytest`.
- Enforcement: `src/api/single-client.test.js` fails on direct `axios` imports or per-page `API_URL` in pages/contexts; shared client is `src/api/axios`, `fetch` streaming allowed in `AIChat.jsx`.
- Frontend vitest config (`vitest.config.ts`, separate from `vite.config.js`): jsdom, `fileParallelism: false`, include `src/**/*.{test,spec}.{js,jsx,ts,tsx}`.
- CI Tests job starts a postgres:15 service (for the alembic `upgrade head` step) and runs pytest with `--cov` flags; Redis is deliberately absent.
- `ENVIRONMENT` is `Literal["dev","test","prod"]` — `production`/`development` raise at import; prod fail-closed (SECRET_KEY ≥32 chars; example DB credentials refused).

## Gotchas

- Two `.env` files: the backend reads `./.env` relative to CWD (i.e. `backend/.env`); the root compose interpolates the root `.env`. Keep `SECRET_KEY` identical in both.
- `main.py` does `os.makedirs("static", exist_ok=True)` relative to CWD; run uvicorn from `backend/`.
- Backend container entrypoint (`backend/entrypoint.sh`) waits for Postgres+Redis, runs `alembic upgrade head`, then `python -m app.scripts.seed_defaults` before `exec`ing the command.
- token_store fails open if Redis is unavailable.
- On this host: no Docker daemon (proot/Termux aarch64) and no backend venv; do not run tests/linters/builds/dev servers/containers locally — verify via GitHub Actions (`gh run`; job logs via `gh api repos/nyeinpyaesone-ui/ERP/actions/jobs/<id>/logs`). Never claim a check passed without a `gh run` result.

## Conventions

- Route: append to `ROUTER_MOUNTS` in `main.py`; guard with `require_permission` referencing a catalogue entry, or `test_permission_consistency.py` fails.
- New permissions: edit `permissions_catalogue.py` only. `has_permission`/`get_user_permissions` live ONLY in `app/services/permissions.py`.
- Datetimes are tz-aware UTC; never reintroduce naive `utcnow`.
- Frontend env contract: only `VITE_API_URL` is read (default `/api/v1`).
- Never hardcode file/test/commit counts in README/STATUS_CHECKLIST; use `git ls-files | wc -l`.
- Push = ask-gate; rm -rf = ask-gate. Conventional Commits.

## CI & deploy

- Workflows: ci.yml, codeql.yml, dev-workspace.yml, ghcr-publish.yml, monitoring.yml, opencode.yml, pr-map-reduce-orchestrator.yml, release.yml.
- ci.yml flow: Gitleaks → Deploy Configuration → Code Quality (ruff+black enforced, mypy advisory) → Tests → Frontend Build → Browser QA → Build Backend/Frontend Image → Security Scan (Trivy) → Publish Images / Deploy to Staging / Deploy to Production / Roll Back Production.
- push to main or v* tag (or a merge-queue `merge_group`) triggers CI; PR targets main; workflow_dispatch is the manual path. **No push deploys automatically**: staging requires manual dispatch on `main` with `deploy_staging=true`; production requires manual dispatch on a `v*` tag with `deploy_production=true`, plus the `can_deploy_*` capability outputs (gated by `*_CONFIGURED` variables and environment SSH secrets `*_HOST`/`*_USER`/`*_SSH_PRIVATE_KEY`/`*_KNOWN_HOSTS`) and a successful `publish-images` job. Rollback (`rollback_production=true`) also needs a `v*` tag but reruns without rebuilding — it does not require `publish-images`.
- dev-workspace.yml is dispatch-only: `build-image` (publishes multi-arch `ghcr.io/nyeinpyaesone-ui/erp-dev-workspace` when `publish_image=true`), `cache-report`, `cache-purge`, `remote-code`. `remote-code` runs a coding agent headless and opens a PR — it never pushes to `main`; requires `OPENCODE_API_KEY` + `REMOTE_CODE_DEPLOY_KEY` (the deploy key bypasses the branch ruleset; without it the push fails at push time). Ledger: `docs/DEV_WORKSPACE.md`.
- ghcr-publish.yml publishes multi-arch images to GHCR after a successful CI push on main/v*; keyless Cosign signing.
- Deploy path: `scripts/deploy-blue-green.sh [environment] [version] [--rollback]`; staging/production on separate hosts. Root `deploy.sh` is legacy — do not use.
- Every workflow `uses:` is pinned to a 40-char commit SHA (a trailing version comment is the convention); Trivy is the only container scanner (Snyk removed).
- PR heads can carry unrelated third-party GitHub App check suites that stay queued forever; merge with `gh pr merge --squash --admin` only after every ERP check (github-actions + github-advanced-security runs) is green on the head SHA.

## Where detail lives

- `docs/README.md` is the index for `docs/` (start with ONBOARDING, EXECUTION_PROCESS, DEV_WORKSPACE, GITHUB_SECRETS, BLUE_GREEN_DEPLOYMENT, OPERATIONS_RUNBOOK, PR_MAP_REDUCE_ORCHESTRATION).
- `.devcontainer/` + `.github/workflows/dev-workspace.yml` — reusable pre-installed dev workspace (Codespaces/local/GHCR), cache control, and remote-code PR dispatch; see `docs/DEV_WORKSPACE.md`.
- `infra/arc/` — optional ARC self-hosted runner scale-set package (rootless DinD values, controller scope, workflow routing, install/validate scripts); see `infra/arc/README.md`. Activation needs owner infrastructure first: K8s ≥1.29 + `helm`/`kubectl` + `jq`, an `erp-arc-github` secret, and the `ERP_ARC_RUNNER=erp-arc` variable — routing covers only `ci.yml`/`dev-workspace.yml` (other workflows hardcode `ubuntu-latest` even when the variable is set). The custom `erp-arc-runner` image is optional: publish it, then digest-pin it (upstream images are already digest-pinned).
- `AGENTS PROFILE/` (state) and `.opencode/skills/`.
