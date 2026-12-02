# GitHub Codespaces Development

This repository provides a dedicated Dev Container for GitHub Codespaces. It is
separate from the production backend and frontend Dockerfiles.

## Create a Codespace

1. Open the [ERP repository](https://github.com/nyeinpyaesone-ui/ERP).
2. To test this pending change, switch to branch `devex/github-codespaces`; after it is merged, use `main`.
3. Select **Code → Codespaces → Create codespace on devex/github-codespaces** (or `main` after merge).
4. Wait for the container build and post-create dependency installation to finish.
5. Open a terminal in the Codespace.

The workspace starts PostgreSQL 15 and Redis 7 as Compose services. Ollama is
not started by default because it is resource-intensive; configure it separately
if a task requires local model inference.

## Run the application

Start the backend in one terminal:

```bash
source backend/.venv/bin/activate
uvicorn app.main:app --reload --host 0.0.0.0 --port 8000
```

Start the web frontend in another terminal:

```bash
cd backend/frontend-react
npm run dev
```

Codespaces forwards port 3000 (Vite) and port 8000 (FastAPI). PostgreSQL and
Redis remain internal Compose services, reachable by their service hostnames
from the workspace; their ports are not exposed publicly. The Vite proxy
forwards `/api` requests to the backend on localhost:8000.

## Database and cache

The Codespaces Compose network provides:

| Service | Host from workspace | Port |
|---|---|---:|
| PostgreSQL | `postgres` | 5432 |
| Redis | `redis` | 6379 |

The workspace receives development-only values for `DATABASE_URL`,
`REDIS_URL`, and `ENVIRONMENT` from `.devcontainer/compose.yaml`. The backend
uses its non-production development default for `SECRET_KEY`; no production
secrets are provisioned. Do not reuse these settings in staging or production,
and do not add production credentials to this file.

Database migrations are not run automatically. When a task requires a migrated
schema, review the migration instructions in
[DATABASE_MIGRATIONS.md](DATABASE_MIGRATIONS.md) and apply the documented
command explicitly.

## Validate changes

```bash
# Backend
source backend/.venv/bin/activate
pytest backend/app/tests -q

# Frontend
cd backend/frontend-react
npm test
npm run lint
npm run build
```

Run the repository's CI workflow before requesting review. A successful
Codespaces build confirms the development container can be created; it does not
by itself establish production-image or deployment readiness.

## Git workflow

Use a feature branch and pull request:

```bash
git switch -c feat/short-description
git status --short
git add <intended-files>
git commit -m "feat: describe the change"
git push -u origin feat/short-description
```

Review the staged diff before committing. `make push` now only pushes the
current non-main branch and never stages or commits files. Direct pushes to
`main` are blocked by that target; use a pull request.
