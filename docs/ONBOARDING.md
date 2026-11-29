# Developer Onboarding Guide

This guide covers the verified local backend and web development workflow.

## Prerequisites

- Python 3.11+
- Node.js 20+ and npm
- Git
- Docker Engine + Docker Compose v2 for containerized PostgreSQL and Redis, **or** native PostgreSQL/Redis installations

> Termux/proot-distro on Android arm64 cannot run Docker. Use native PostgreSQL/Redis and follow [the platform notes](END_USER_INSTALL.md#termux--proot-distro-android-arm64).

## 1. Clone and bootstrap

```bash
git clone https://github.com/nyeinpyaesone-ui/ERP.git
cd ERP
./scripts/setup.sh
```

The bootstrap script:

- Creates root `.env` for Docker Compose and `backend/.env` for a locally run API. Existing non-placeholder settings are preserved; missing/template values are filled.
- Generates a random development `SECRET_KEY` and database password when creating new environment files.
- Installs Python dependencies from `backend/requirements-dev.txt`.
- Installs the frontend exactly from `backend/frontend-react/package-lock.json` using `npm ci`.
- Does not start containers, run migrations, or install the unverified mobile app.

Keep `SECRET_KEY` identical in root `.env` and `backend/.env`. Their database and Redis URLs intentionally differ: root Compose configuration uses the service names `postgres` and `redis`, while the locally run backend uses `localhost`.

## 2. Start PostgreSQL and Redis

On a Docker-capable host:

```bash
docker compose up -d postgres redis
```

The root `.env` is used for Compose interpolation. The backend's `backend/.env` uses localhost addresses so a locally running API can connect to the published ports.

On a host without Docker, install and start PostgreSQL and Redis natively, then confirm the connection settings in `backend/.env`. Do not run `docker compose` in Termux/proot-distro.

## 3. Run the backend and frontend

Backend terminal:

```bash
cd backend
. venv/bin/activate
uvicorn app.main:app --reload
```

Frontend terminal:

```bash
cd backend/frontend-react
npm run dev
```

Open:

- Web app: http://localhost:3000
- API: http://localhost:8000
- Swagger UI: http://localhost:8000/docs

The frontend is the Vite/React app in `backend/frontend-react`. There is no supported top-level `frontend/` app.

## 4. Validate changes

```bash
# Backend + frontend tests
make test

# Linters
make lint

# Repository guard
make guard
```

Backend tests use SQLite in-memory fixtures/mocks and frontend Vitest tests do not require the API to be running. Runtime routes that use PostgreSQL or Redis require those services to be available.

## Project layout

```
ERP/
├── backend/
│   ├── app/                  # FastAPI application, routers, services, tests
│   ├── alembic/              # Database migrations
│   ├── requirements.txt
│   ├── requirements-dev.txt
│   └── frontend-react/       # Canonical Vite/React frontend
├── mobile/                   # Expo app; currently unverified and not in CI
├── docs/                     # Developer and operations documentation
├── infra/k8s/                # Kustomize base and overlays
├── scripts/                  # Setup, verification, deployment utilities
├── docker-compose.yml        # Root development Compose stack
├── Makefile
├── .env.example
└── AGENTS.md                 # Repository-specific engineering instructions
```

## Technology baseline

| Layer | Technology |
|---|---|
| Backend API | Python 3.11+, FastAPI, SQLAlchemy |
| Web frontend | React 18, Vite 6, JSX |
| Mobile | Expo (not part of the verified bootstrap) |
| Database | PostgreSQL 15 |
| Cache | Redis 7 |
| AI runtime | Ollama (optional for core API/web startup) |
| Tests | Pytest, Vitest |
| Quality | Ruff, Black, ESLint |

## Daily workflow

```bash
git checkout main
git pull --ff-only origin main
git checkout -b feature/your-change

# Edit and validate
make test
make lint
make guard

git add <changed-files>
git commit -m "fix: describe the change"
git push -u origin feature/your-change
```

See [CONTRIBUTING.md](../CONTRIBUTING.md) for the review and contribution process.
