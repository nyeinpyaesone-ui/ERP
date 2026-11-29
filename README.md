# ERP SOLUTION

[![GitHub Actions](https://github.com/nyeinpyaesone-ui/ERP/actions/workflows/ci.yml/badge.svg)](https://github.com/nyeinpyaesone-ui/ERP/actions)
[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](https://opensource.org/licenses/MIT)
[![Python 3.11+](https://img.shields.io/badge/python-3.11+-blue.svg)](https://www.python.org/downloads/)
[![Node 20+](https://img.shields.io/badge/node-20+-green.svg)](https://nodejs.org/)
[![React Native](https://img.shields.io/badge/react--native-0.74+-blue.svg)](https://reactnative.dev/)
[![Docker](https://img.shields.io/badge/docker-ready-blue.svg)](https://www.docker.com/)
[![Kubernetes](https://img.shields.io/badge/kubernetes-ready-blue.svg)](https://kubernetes.io/)

> Enterprise-grade AI-powered ERP system with 12 modules and a full CI/CD pipeline.

## 🏗️ Platform Overview

| Module | Version | Files | Status |
|--------|---------|-------|--------|
| Core System | v2.2 | 91 | ✅ |
| BI Dashboard | v3.2 | 20 | ✅ |
| Retail POS | v2.9 | 9 | ✅ |
| Manufacturing/MRP | v2.7 | 10 | ✅ |
| E-commerce | v3.0 | 12 | ✅ |
| Mobile App | v2.5 | 17 | ✅ |
| Kubernetes | v3.1 | 22 | ✅ |
| DevOps/CI/CD | — | 10 | ✅ |
| Knowledge System | — | 21 | ✅ |
| Integration | — | 7 | ✅ |
| Legacy v2.1 | v2.1 | 31 | ✅ |
| Legacy v1.8 | v1.8 | 29 | ✅ |

**Tag `v1.0.0`: 274 tracked files, 3 commits — production-ready** (current tree size: `git ls-files | wc -l`)

> Note: the module-file column above sums to 279; `274` is the total tracked-file count at tag `v1.0.0`, not the column sum.

## 🚀 Quick Start

### Prerequisites
- Python 3.11+
- Node.js 20+ and npm
- Docker Engine with the Docker Compose v2 plugin for containerized PostgreSQL/Redis

> **Termux / proot-distro (Android arm64):** Docker cannot run in this environment. Use native PostgreSQL/Redis instead; see [the native setup notes](docs/END_USER_INSTALL.md#termux--proot-distro-android-arm64).

### Bootstrap the development environment

```bash
git clone https://github.com/nyeinpyaesone-ui/ERP.git
cd ERP
./scripts/setup.sh
```

The script installs backend development requirements and the frontend's locked npm dependencies. It creates root `.env` for Docker Compose and `backend/.env` for a locally run API. Existing non-placeholder settings are preserved; missing/template secrets are generated. It does not start services.

### Start the development stack

On a Docker-capable host, start only the database and cache containers:

```bash
docker compose up -d postgres redis
```

Then run the API and web app in separate terminals:

```bash
# Terminal 1 — Backend API
cd backend
. venv/bin/activate
uvicorn app.main:app --reload

# Terminal 2 — Web frontend
cd backend/frontend-react
npm run dev
```

- Web app: http://localhost:3000
- API: http://localhost:8000
- API docs: http://localhost:8000/docs

The backend test suite and frontend unit tests can run without starting PostgreSQL/Redis or the API:

```bash
make test
```

The Expo mobile directory is not part of the verified backend/web bootstrap and is not installed by `scripts/setup.sh`.

## 📦 Architecture

```
┌─────────────────────────────────────────────────────────┐
│                      Frontend Layer                      │
│  ┌──────────┐ ┌──────────┐ ┌──────────┐ ┌──────────┐  │
│  │  React   │ │  Mobile  │ │  Admin   │ │ Customer │  │
│  │  Web App │ │  App     │ │  Portal  │ │  Portal  │  │
│  └──────────┘ └──────────┘ └──────────┘ └──────────┘  │
├─────────────────────────────────────────────────────────┤
│                      API Gateway                         │
│              FastAPI + OpenAPI + WebSocket               │
├─────────────────────────────────────────────────────────┤
│                    AI Intelligence Layer                 │
│  ┌──────────┐ ┌──────────┐ ┌──────────┐ ┌──────────┐  │
│  │  RAG     │ │  Agent   │ │  LLM     │ │ Forecast │  │
│  │  Engine  │ │  Orchestr│ │  Service │ │  Engine  │  │
│  └──────────┘ └──────────┘ └──────────┘ └──────────┘  │
├─────────────────────────────────────────────────────────┤
│                   Core ERP Modules                       │
│  CRM │ HR │ Inventory │ Finance │ Manufacturing │ POS  │
├─────────────────────────────────────────────────────────┤
│                   Data & Infrastructure                  │
│  PostgreSQL │ Redis │ Ollama │ Docker │ GitHub Actions │
└─────────────────────────────────────────────────────────┘
```

## 📚 Documentation

### Production Operations
| Document | Description |
|----------|-------------|
| [docs/END_USER_INSTALL.md](docs/END_USER_INSTALL.md) | **One-command production install** (domain, SSL, deploy) |
| [docs/BLUE_GREEN_DEPLOYMENT.md](docs/BLUE_GREEN_DEPLOYMENT.md) | Zero-downtime deploy & rollback procedures |
| [docs/BACKUP_RESTORE.md](docs/BACKUP_RESTORE.md) | Automated backup, restore, disaster recovery |
| [docs/SSL_CERTIFICATES.md](docs/SSL_CERTIFICATES.md) | Let's Encrypt cert management & auto-renewal |
| [docs/PRODUCTION_DEPLOYMENT.md](docs/PRODUCTION_DEPLOYMENT.md) | Full production deployment guide (Docker/K8s) |
| [docs/PRODUCTION_SETUP.md](docs/PRODUCTION_SETUP.md) | Server provisioning & configuration |

### Development
| Document | Description |
|----------|-------------|
| [docs/ONBOARDING.md](docs/ONBOARDING.md) | Developer onboarding |
| [docs/API_SUMMARY.md](docs/API_SUMMARY.md) | API endpoints and authentication |
| [docs/DATABASE_MIGRATIONS.md](docs/DATABASE_MIGRATIONS.md) | Alembic migration guide |
| [docs/TESTING.md](docs/TESTING.md) | Testing strategy guide |
| [docs/GITHUB_SECRETS.md](docs/GITHUB_SECRETS.md) | CI/CD secrets setup |
| [docs/TROUBLESHOOTING.md](docs/TROUBLESHOOTING.md) | Common issues & fixes |
| [docs/FAQ.md](docs/FAQ.md) | Frequently asked questions |

### Architecture & Governance
| Document | Description |
|----------|-------------|
| [docs/ARCHITECTURE_DECISIONS.md](docs/ARCHITECTURE_DECISIONS.md) | ADR records |
| [CONTRIBUTING.md](CONTRIBUTING.md) | Development workflow, commit conventions |
| [CHANGELOG.md](CHANGELOG.md) | Version history and release notes |

## 🛠️ Management Commands

```bash
# Repository management
./scripts/gh-manager.sh status     # Show status
./scripts/gh-manager.sh verify     # Full verification
./scripts/gh-manager.sh tag v1.1.0 # Create release

# Development
make dev        # Start database/cache containers and print local app commands
make test       # Run backend pytest + frontend Vitest
make lint       # Run backend and frontend linters
make guard      # Run repository guard checks
make clean      # Clean build artifacts
```

## 🛡️ Security

- JWT-based authentication
- Role-based access control (RBAC)
- Row-level security (RLS) for multi-tenancy
- API rate limiting
- Input validation and sanitization
- CORS protection
- Secrets management via GitHub Actions

## 🌍 Internationalization

- English (en) — Primary
- Myanmar (my) — Burmese with Pyidaungsu font
- Extensible for additional languages

## 📊 Monitoring

- Health checks are exposed by the API; see [docs/API_SUMMARY.md](docs/API_SUMMARY.md) for the current routes.
- Structured logging with correlation IDs.

## 🤝 Contributing

1. Fork the repository
2. Create a feature branch: `git checkout -b feature/your-feature`
3. Commit with convention: `feat:`, `fix:`, `docs:`, etc.
4. Push and open a Pull Request

See [CONTRIBUTING.md](CONTRIBUTING.md) for details.

## 📄 License

[MIT License](LICENSE) — ERP SOLUTION Contributors

## 🆘 Support

| Contact | Details |
|---------|---------|
| **Email** | nyeinpyaesone273@gmail.com |
| **LinkedIn** | [linkedin.com/in/nyein-pyae-sone-3250501ba](https://linkedin.com/in/nyein-pyae-sone-3250501ba) |
| **GitHub** | [github.com/nyeinpyaesone-ui/ERP](https://github.com/nyeinpyaesone-ui/ERP) |
| **Phone** | +959699795380 |
| **Issues** | [GitHub Issues](https://github.com/nyeinpyaesone-ui/ERP/issues) |

---

Built with ❤️ by the ERP SOLUTION Team
