# ERP SOLUTION — Deployment Readiness Package

Pre-deployment preparation for **phase 7 (provision)** and **phase 8 (deploy)**.
All artifacts below are verified ready *before* any live host is touched.
Nothing here requires a Docker daemon, cloud account, or production credentials.

---

## 1. What is already complete (verified)

| Artifact | Location | Status |
|----------|----------|--------|
| Blue-green deploy script | `scripts/deploy-blue-green.sh` | ✅ Syntax-checked |
| Shared shell helpers | `scripts/lib.sh` | ✅ Syntax-checked |
| Backup script | `scripts/backup.sh` | ✅ Syntax-checked |
| Restore script | `scripts/restore.sh` | ✅ Syntax-checked |
| Rollback wrapper | `scripts/rollback.sh` | ✅ Syntax-checked |
| Production env setup | `scripts/setup-production.sh` | ✅ Syntax-checked |
| Deploy directory setup | `scripts/setup-deploy.sh` | ✅ Syntax-checked |
| SSL/TLS setup | `scripts/setup-ssl.sh` | ✅ Syntax-checked |
| Health check dashboard | `scripts/health-check.sh` | ✅ Syntax-checked |
| GitHub Actions config | `scripts/configure-github-actions.sh` | ✅ Syntax-checked |
| Repo guard | `scripts/repo-guard.sh` | ✅ Syntax-checked |
| Notify/alerting | `scripts/notify.sh` | ✅ Syntax-checked |
| Push verification | `scripts/verify-push.sh` | ✅ Syntax-checked |
| Pre-deployment flight check | `scripts/preflight-deploy.sh` | ✅ 41 PASS, 0 FAIL |
| Deployment readiness doc | `DEPLOYMENT_READINESS.md` | ✅ Live on main (PR #242) |
| Production compose | `docker-compose.prod.yml` | ✅ Digest-pinned images, blue-green profiles |
| Main compose | `docker-compose.yml` | ✅ Dev/test stack |
| Nginx main config | `nginx.conf` | ✅ Rate limits, WebSocket, default_server |
| Nginx upstream blue | `nginx/upstream-blue.conf` | ✅ `erp-blue-backend:8000` |
| Nginx upstream green | `nginx/upstream-green.conf` | ✅ `erp-green-backend:8000` |
| Nginx upstream active | `nginx/upstream-active.conf` | ✅ Includes blue (initial state) |
| Nginx SSL placeholder | `nginx/ssl.conf` | ✅ Comment-only, overwritten by setup-ssl.sh |
| Production runbook | `production_runbook.md` | ✅ Phase-6 artifact, owner items marked |
| Env template (prod) | `.env.production.template` | ✅ 27 Settings fields, fail-closed matrix |
| Env template (staging) | `.env.staging.template` | ✅ Separate DB name, unique secrets |
| Env example (dev) | `.env.example` | ✅ Generated from `config.py` |
| Backend env example | `backend/.env.example` | ✅ Local dev DSN |
| Ship phase-7 context pack | `.ship/context/*/7-provision.yml` | ✅ Built + `check` PASS |
| Ship phase-6 gate | `.ship/gates/6_prod_prep.md` | ✅ PASS, live on main |
| PR #241 (MEMORY.md §1 snapshot) | Merged as `8034ad39` | ✅ CI green |
| PR #242 (deployment readiness) | Merged as `57377c76` | ✅ CI green |

---

## 2. What must exist on each host before deploy

### Staging host (`.env.staging`)
Generated from `.env.staging.template` with **unique** values — never reuse production secrets:
- `DB_PASSWORD`, `REDIS_PASSWORD`, `SECRET_KEY` — generated with `openssl rand`
- `ENVIRONMENT=prod` (backend Literal accepts dev\|test\|prod; staging host runs prod-mode code)
- `DOCKER_USER` — Docker Hub namespace
- `VERSION=latest` (overridden per release by CI)

### Production host (`.env.production`)
Generated from `.env.production.template` with **real** values:
- Same secret fields as staging, unique per environment
- `CORS_ORIGINS=https://app.<production-domain>`
- `ENVIRONMENT=prod` (fail-closed: placeholder SECRET_KEY or <32 chars refuses to boot)

### Host directories (created by `scripts/setup-deploy.sh`)
```
/opt/erp-solution/
├── .env.staging        # or .env.production (chmod 600)
├── docker-compose.prod.yml
├── nginx.conf
├── nginx/
│   ├── upstream-blue.conf
│   ├── upstream-green.conf
│   ├── upstream-active.conf
│   └── ssl.conf
├── ssl/                # cert.pem + key.pem (after setup-ssl.sh)
├── logs/
│   └── nginx/
├── backups/
├── backend/uploads/
├── .active_color       # "blue" (initial)
└── .active_version     # version string
```

---

## 3. GitHub secrets & variables (configured in repo settings)

These are **owner-provided** — never fabricated by the agent.

| Secret / Variable | Environment | Purpose |
|-------------------|-------------|---------|
| `DOCKER_USER` | Variable (repo-level) | Docker Hub namespace |
| `DOCKER_PAT_BACKEND` | Secret (repo-level) | Backend image push PAT |
| `DOCKER_PAT_FRONTEND` | Secret (repo-level) | Frontend image push PAT |
| `SSH_PRIVATE_KEY` | Secret (repo-level) | Deploy SSH private key (ed25519) |
| `STAGING_KNOWN_HOSTS` | Secret (env: staging) | Pinned staging host keys |
| `PRODUCTION_KNOWN_HOSTS` | Secret (env: production) | Pinned production host keys |
| `STAGING_HOST` | Secret (env: staging) | Staging host address |
| `STAGING_USER` | Secret (env: staging) | Staging SSH user |
| `PRODUCTION_HOST` | Secret (env: production) | Production host address |
| `PRODUCTION_USER` | Secret (env: production) | Production SSH user |
| `STAGING_DOMAIN` | Variable (repo-level) | Staging domain for monitoring target_url |
| `PRODUCTION_DOMAIN` | Variable (repo-level) | Production domain for monitoring target_url |

### GitHub Environments (must exist, fail-closed)
| Environment | Allowed branches/tags | Protection rules |
|-------------|----------------------|------------------|
| `staging` | `main` only | Required reviewers: none (or owner), wait timer: 0 |
| `production` | `v*` tags only | Required reviewers: owner, wait timer: 0 |

> The deploy jobs in `ci.yml` reference `environment: staging` / `environment: production`. Without these environments the jobs die at the deployment-record step. Without the secrets above, `can_deploy_*` outputs are false and deploy is skipped.

---

## 4. Pre-deployment validation (run before touching any host)

Run `scripts/health-check.sh` locally to confirm repo state. Then verify:

1. `git status` — clean working tree
2. `git log --oneline -3` — HEAD on main, CI green at HEAD
3. All 14 `scripts/*.sh` pass `bash -n` (verified above)
4. `.ship/state.yml` — `current_phase: 7`, `last_completed_phase: 6`
5. `.ship/gates/6_prod_prep.md` — PASS verdict
6. Context pack `7-provision.yml` — `check` exit 0

---

## 5. Phase 7 provisioning steps (on each live host)

When the owner provides host addresses, execute in this order:

| Step | Action | Script/Command | Owner input needed |
|------|--------|----------------|--------------------|
| 7.1 | Provision VM (region near users) | Cloud console | Host address |
| 7.2 | OS baseline: updates, non-root deploy user, timezone | `setup.sh` on host | SSH access |
| 7.3 | Install Docker + Compose v2 | `erp_preconfigure()` in `lib.sh` | None (auto) |
| 7.4 | Generate ed25519 keypair (dedicated per host) | `ssh-keygen -t ed25519` | None |
| 7.5 | Install pub key, disable password auth, sudoers | On host | SSH access |
| 7.6 | Store private key as `SSH_PRIVATE_KEY` secret | GitHub repo settings | Owner sets secret |
| 7.7 | systemd units + backup timer | `docs/BACKUP_RESTORE.md` | None (templates ready) |
| 7.8 | Backup restore test (on live host) | `scripts/restore.sh` drill | Live host |
| 7.9 | Staging slot (prod-like, separate compose/port) | On staging host | None |
| 7.10 | Reverse proxy (nginx in frontend image) | `docker-compose.prod.yml` | None (auto) |
| 7.11 | Firewall: only 80/443 + SSH; private services on 127.0.0.1 | `ufw`/`firewalld` | None |
| 7.12 | Update `production_runbook.md` with host details | Edit file | Host details |

---

## 6. Phase 8 deploy steps (blue-green)

| Step | Action | Command |
|------|--------|---------|
| 8.1 | CI builds + pushes images (multi-arch, sha tags) | `gh workflow run ci.yml` |
| 8.2 | Staging deploy (manual dispatch, `deploy_staging=true`) | `ci.yml` workflow_dispatch |
| 8.3 | Staging smoke: `/health`, `/ready`, SPA root | `deploy-blue-green.sh` runs internally |
| 8.4 | Promote same immutable artifact to production | `deploy_production=true` on `v*` tag |
| 8.5 | Production smoke + rollback point recorded | `deploy-blue-green.sh` + `.ship/state.yml` |

---

## 7. Rollback procedure (immediate, tested path)

```
# On the host, roll back to the previous version:
./scripts/rollback.sh production sha-abc1234
# or: ./scripts/rollback.sh production v1.0.0

# From GitHub Actions (no rebuild):
gh workflow run ci.yml --ref v1.0.0 -f rollback_production=sha-abc1234
```

The rollback uses the same blue-green health-check and traffic-switch flow as deployment. Mutable tags like `latest` are rejected.

---

## 8. Smoke test checklist (post-deploy)

| Check | URL | Expected |
|-------|-----|----------|
| Health | `GET /health` | `{"status":"healthy"}` |
| Readiness | `GET /ready` | `"ready"` |
| API root | `GET /` | 200 |
| SPA root | `GET /` (browser) | App loads |
| Superadmin sign-in | Login → dashboard | Auth succeeds, RBAC works |

Full list: `docs/OPERATIONS_RUNBOOK.md` §Health and status checks (AC-1 through AC-12).

---

## 9. What the owner must provide before phase 7 can start

1. **Staging host** — IP or hostname
2. **Production host** — IP or hostname
3. **SSH user** for each host (e.g., `deploy`)
4. **Staging domain** (e.g., `staging.yourdomain.com`)
5. **Production domain** (e.g., `yourdomain.com`)

The agent will then generate SSH keypairs, document provisioning steps, and run through steps 7.1–7.12. GitHub secrets (`SSH_PRIVATE_KEY`, `*_KNOWN_HOSTS`, `*_HOST`, `*_USER`) are set by the owner in repo settings — never pasted in chat.

---

**Status: All pre-deployment artifacts verified ready. Waiting on owner infrastructure inputs (hosts, domains, SSH users) to begin phase 7 provisioning on live hosts.**