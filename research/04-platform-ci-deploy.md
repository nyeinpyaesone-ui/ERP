# 04 — Platform / CI / Deploy / Constraints

## Runtime & packaging (facts)
- Root compose (`docker-compose.yml`): Postgres 15, Redis 7, backend (FastAPI/uvicorn), frontend (static build served by nginx), Ollama 0.9.6. Backend depends on Postgres health + Redis started.
- Backend container entrypoint (`backend/entrypoint.sh`): waits for Postgres+Redis, runs `alembic upgrade head`, runs `python -m app.scripts.seed_defaults`, then execs command.
- Frontend container: nginx serves built SPA and proxies `/api` to backend (per AGENTS/compose comments).
- `backend/docker-compose.yml` exists but is nested/unused (AGENTS) — drift trap.

## CI/CD (facts)
- Workflows (7): `ci.yml`, `codeql.yml`, `ghcr-publish.yml`, `monitoring.yml`, `opencode.yml`, `pr-map-reduce-orchestrator.yml`, `release.yml`.
- `ci.yml` (main gate) includes: Gitleaks, Code Quality (ruff+black enforced, mypy advisory), Tests (postgres service, alembic upgrade head, pytest + coverage), Frontend Build (eslint/vitest/vite build), Browser QA, image builds, Trivy scan, gated publish/deploy/rollback.
- Triggers: push to `main` or `v*`; PR targets `main`; `workflow_dispatch` manual.
- Redis absent in CI tests by design (token_store fails open) per AGENTS.
- Deploy path: `scripts/deploy-blue-green.sh <env> <version> [--rollback]`. **No push deploys automatically**: staging requires manual `workflow_dispatch` on `main` with `deploy_staging=true`; production/rollback require manual dispatch on a `v*` tag with `deploy_production=true` or `rollback_production`, plus `can_deploy_*` secrets and a successful `publish-images` job (`.github/workflows/ci.yml:750-760`, `:910-921`, `:1070-1076`).

## Host/environment constraints (facts from AGENTS/MEMORY)
- This execution host: no Docker daemon (proot/Termux aarch64), no backend venv. Local tests/linters/builds/dev servers/containers must not be run here.
- Verification source of truth: GitHub Actions (`gh run` / job logs). Never claim verification without a run/result.
- GitHub auth available for `nyeinpyaesone-ui/ERP` via `gh`.
- External websearch/webfetch unavailable (billing/transport) in this environment; use `gh` API and local files.

## Operational risks / drift
- Two `.env` files: backend reads `backend/.env` (CWD-relative); root compose interpolates root `.env`; `SECRET_KEY` must match.
- `main.py` creates `static/` relative to CWD; uvicorn must run from `backend/`.
- `ENVIRONMENT` is strict literal `dev|test|prod`; prod is fail-closed.
- Nested `backend/docker-compose.yml` and `infra/k8s/` (not wired to CI) can confuse operators.
- Deploy jobs fail closed when required secrets/vars/known_hosts missing (documented in AGENTS/MEMORY).

## Evidence gaps
- No local runtime smoke possible on this host.
- Actual staging/production host provisioning state is outside repo and blocked by owner inputs per MEMORY (phase 7).
