# Documentation Index — Layered

> Index of the `docs/` folder, separated into layers by audience and lifecycle stage.
> Files are **not** physically moved between sub-folders (cross-references from `AGENTS.md`,
> `production_runbook.md`, and `.opencode/skills/` point at flat `docs/<name>.md` paths);
> the layering below is logical. When a doc is added, add it to exactly one layer here.

## Layer 0 — Orientation (read first)

| Doc | Purpose |
|---|---|
| [ONBOARDING.md](ONBOARDING.md) | Developer onboarding — environment, first run, productive in ~30 min |
| [SOFTWARE_ARCHITECTURE.md](SOFTWARE_ARCHITECTURE.md) | As-built architecture baseline (backend, frontend, mobile, infra) |
| [ARCHITECTURE_DECISIONS.md](ARCHITECTURE_DECISIONS.md) | Architecture Decision Records (why FastAPI, etc.) |
| [FAQ.md](FAQ.md) | Frequently asked questions |

## Layer 1 — Development

| Doc | Purpose |
|---|---|
| [TESTING.md](TESTING.md) | Testing strategy and how to run backend/frontend suites |
| [DATABASE_MIGRATIONS.md](DATABASE_MIGRATIONS.md) | Alembic migration workflow (chain 001→009) |
| [API_SUMMARY.md](API_SUMMARY.md) | **Generated** from live OpenAPI — 102 paths; regenerate, don't hand-edit |
| [PR_MAP_REDUCE_ORCHESTRATION.md](PR_MAP_REDUCE_ORCHESTRATION.md) | PR map-reduce orchestration workflow |
| [DEV_WORKSPACE.md](DEV_WORKSPACE.md) | Reusable pre-installed dev container (Codespaces/GHCR), Actions cache control and remote-code PR workflow |
| [integration/](integration/) | Integration examples (see `integration/README-Integration.md`) |

## Layer 2 — Operations (run a live system)

| Doc | Purpose |
|---|---|
| [OPERATIONS_RUNBOOK.md](OPERATIONS_RUNBOOK.md) | Day-2 procedures for the Compose stack: services, deploys, rollback, TLS, incidents |
| [TROUBLESHOOTING.md](TROUBLESHOOTING.md) | Common issues and fixes |
| [MONITORING_ALERTING.md](MONITORING_ALERTING.md) | Health/readiness probes, Prometheus metrics, alert channels |
| [BACKUP_RESTORE.md](BACKUP_RESTORE.md) | Backup scheduling (`scripts/backup.sh`), restore drills, offsite option |
| [DISASTER_RECOVERY.md](DISASTER_RECOVERY.md) | RTO/RPO and rebuild scenarios 1–4 |

## Layer 3 — Deployment & release (stand up / ship a system)

| Doc | Purpose |
|---|---|
| [PRODUCTION_SETUP.md](PRODUCTION_SETUP.md) | Production server setup guide (host bootstrap) |
| [PRODUCTION_DEPLOYMENT.md](PRODUCTION_DEPLOYMENT.md) | Production deployment guide (architecture overview) |
| [BLUE_GREEN_DEPLOYMENT.md](BLUE_GREEN_DEPLOYMENT.md) | Zero-downtime blue-green deploys via `scripts/deploy-blue-green.sh` |
| [SSL_CERTIFICATES.md](SSL_CERTIFICATES.md) | Let's Encrypt certificate management |
| [END_USER_INSTALL.md](END_USER_INSTALL.md) | End-user production installation via `install.sh` |
| [GITHUB_SECRETS.md](GITHUB_SECRETS.md) | Every secret/variable the workflows read, and how to set it |

## Entry points outside `docs/`

- [`../production_runbook.md`](../production_runbook.md) — canonical production checklist (phase-6 artifact); consolidates Layers 2–3.
- [`../AGENTS.md`](../AGENTS.md) — repo facts, commands, gotchas, CI contract (authoritative for agents).
- [`../DEPLOYMENT_GUIDE.md`](../DEPLOYMENT_GUIDE.md), [`../DOCKER_QUICKSTART.md`](../DOCKER_QUICKSTART.md), [`../DOCKER_PUSH_GUIDE.md`](../DOCKER_PUSH_GUIDE.md), [`../DOCKER_TROUBLESHOOT.md`](../DOCKER_TROUBLESHOOT.md), [`../GITHUB_SECRETS_SETUP.md`](../GITHUB_SECRETS_SETUP.md) — root-level guides (legacy/quickstart surface; `docs/` versions win on conflict).

## Execution process

The ordered, necessary steps from the current pipeline state to a running production
system (with owner vs. agent responsibilities) live in [EXECUTION_PROCESS.md](EXECUTION_PROCESS.md).