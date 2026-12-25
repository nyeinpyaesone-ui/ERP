# Operations Runbook

Operational procedures for the Docker Compose production stack installed under
`/opt/erp-solution`. All Compose commands must use the environment file and no
`-p` override so they resolve the same default project (`erp-solution`) as
`install.sh`, `scripts/backup.sh`, `scripts/restore.sh`, and
`scripts/deploy-blue-green.sh`:

```bash
cd /opt/erp-solution
docker compose --env-file .env.production -f docker-compose.prod.yml <command>
```

For staging use `.env.staging` and run the same commands on the separate staging
host.

## Service layout

| Service | Container | Notes |
|---|---|---|
| PostgreSQL | `erp-postgres` | Shared by blue and green; no published host port |
| Redis | `erp-redis` | Token denylist + cache; password-protected |
| Ollama | `erp-ollama` | Internal AI runtime; no published host port |
| Nginx | `erp-nginx` | Only public ports (`80`, `443`) |
| Backend (blue) | `erp-blue-backend` | Default profile |
| Frontend (blue) | `erp-blue-frontend` | Default profile |
| Backend (green) | `erp-green-backend` | `--profile blue-green` |
| Frontend (green) | `erp-green-frontend` | `--profile blue-green` |

Only one color receives live traffic. Live state is recorded in
`/opt/erp-solution/.active_color` (`blue` or `green`) and
`/opt/erp-solution/.active_version` (last deployed tag).

## Health and status checks

From the host:

```bash
curl -fsS http://127.0.0.1/health
curl -fsS http://127.0.0.1/ready
curl -fsS http://127.0.0.1/metrics | head
```

- `GET /health` (also `/api/v1/health`) is a liveness probe: `{"status":"healthy"}`.
- `GET /ready` (also `/api/v1/ready`) returns `200` with `status: "ready"` when
  PostgreSQL and Redis responds, or `status: "not_ready"` with per-dependency
  `checks` details. It reports dependency failure in the body, not HTTP 503.
- `GET /metrics` exposes Prometheus metrics.
- Check containers: `docker compose ... ps` and inspect the active backend log.

## Deploy

Normal deployments are manual GitHub Actions dispatches from the repository's
`CI` workflow:

1. **Staging:** dispatch `CI` on `main` with `deploy_staging=true` (and optional
   `rollback` target for a staging rollback). `main` must have a successful CI
   run and the `staging` environment secret set.
2. **Production:** create a semver tag `vX.Y.Z` on a commit already on `main`
   that has a successful `main` CI run, let CI build/scan/publish it, then
   dispatch `CI` on that `v*` tag with `deploy_production=true`. The
   `production` environment requires reviewer approval.

CI builds images locally, scans them with Trivy, pushes immutable `sha-*` and
release tags only after the security job passes, then deploys. Pulling and
starting the inactive color, health/smoke tests, traffic switch, and cleanup
are performed by `scripts/deploy-blue-green.sh`. Logs are written to
`/opt/erp-solution/logs/deploy-*.log`.

Manual server-side equivalent (for recovery/testing, usually after the image
tag exists in the registry):

```bash
./scripts/deploy-blue-green.sh production v1.2.3
```

Required host setup is documented in `docs/GITHUB_SECRETS.md` and
`docs/BLUE_GREEN_DEPLOYMENT.md`.

## Rollback

Rollback and deployment share the same blue-green flow: the requested tag is
pulled, started in the inactive color, health-checked, smoke-tested, and only
then given traffic.

```bash
# GitHub Actions: dispatch CI on the release tag with
# rollback_production=<sha-* or v* tag> (no deploy_production input).

# On the host:
./scripts/rollback.sh production v1.2.2
# Equivalent:
./scripts/deploy-blue-green.sh production v1.2.2 --rollback
```

The target tag must be an immutable `sha-*` image tag or a `v*` release tag;
`latest` is rejected. Both backend and frontend images must exist under the
same tag. If the target fails health or smoke checks before the traffic switch,
the current color stays live. If post-switch smoke tests fail, the script
switches traffic back and restores `.active_version`.

## Restart, stop, and logs

```bash
# Status and logs
docker compose --env-file .env.production -f docker-compose.prod.yml ps
docker compose --env-file .env.production -f docker-compose.prod.yml logs -f --tail 200 backend
docker compose --env-file .env.production -f docker-compose.prod.yml logs -f --tail 200 nginx

# Restart a service without deleting data
docker compose --env-file .env.production -f docker-compose.prod.yml restart backend

# Reload nginx after a config change (validate first)
docker exec erp-nginx nginx -t && docker exec erp-nginx nginx -s reload
```

The active color may be blue (`backend`/`frontend`) or green
(`--profile blue-green backend-green frontend-green`); check `.active_color`
before restarting the application services.

## Database and migrations

Migrations run automatically on backend container start via
`backend/entrypoint.sh`. To run them explicitly:

```bash
docker compose --env-file .env.production -f docker-compose.prod.yml \
  run --rm --no-deps backend alembic upgrade head
```

Never edit `.active_color`, `.active_version`, or the migration history by hand.

## Backups and restore drills

`install.sh` schedules these under `/etc/cron.d/erp-backup`:

- Daily at `02:00`: `scripts/backup.sh /opt/erp-solution/backups production`
  writes `backups/erp_backup_production_<timestamp>/` (mode `700`) containing
  `database.sql`, secret-free `source_code.tar.gz`, redacted `env.template`,
  and `manifest.txt`. Logs: `logs/backup.log`.
- Weekly Sunday at `03:30`: `scripts/restore.sh --latest production
  --database erp_restore_drill` restores the latest complete backup into a
  throwaway database without touching production. Logs:
  `logs/restore-drill.log`.

Manual commands and validation steps are in `docs/BACKUP_RESTORE.md` and
`docs/DISASTER_RECOVERY.md`.

## TLS certificates

`install.sh` requests a SAN certificate for `api.<domain>` and `app.<domain>`
before writing `nginx/ssl.conf` and starting nginx, and installs
`/etc/cron.d/erp-certbot-renewal` (daily `03:00`) to copy renewed files into
`/opt/erp-solution/ssl/live/<api-domain>/` and reload `erp-nginx`.

Manual issuance/renewal check:

```bash
./scripts/setup-ssl.sh api.example.com ops@example.com
# --staging uses the Let's Encrypt staging CA
certbot renew --dry-run
docker exec erp-nginx nginx -t
```

`scripts/setup-ssl.sh` also writes `/opt/erp-solution/scripts/renew-ssl.sh`
and adds a `0 3 * * *` cron entry for the invoking user when run outside the
installer.

## Incident quick checks

| Symptom | First checks |
|---|---|
| `/health` fails or 502 from nginx | `docker compose ps`, active backend logs, `docker exec erp-nginx nginx -t`, check `.active_color` |
| `/ready` shows `database` failed | `docker compose logs postgres`, disk space, `pg_isready` inside `erp-postgres` |
| `/ready` shows `redis` failed | `docker compose logs redis`; refresh/logout return 503 while revocation store is unwritable, ordinary validation fails open with a 5-second retry backoff |
| Deploy stuck "Waiting for health" | `docker logs erp-<new-color>-backend --tail 100`, check env file, migrations, registry pull |
| Deploy smoke test failed | `docker logs erp-<color>-backend`, inspect `logs/deploy-*.log`; current color remains live |
| Backup cron log shows error | Run `./scripts/backup.sh /opt/erp-solution/backups production` manually and verify `erp-postgres` is running; backup exits non-zero instead of writing an incomplete directory |
| Certificate expired | Check `/etc/cron.d/erp-certbot-renewal` and `logs/ssl-setup-*.log`, run `certbot renew --dry-run`, then `./scripts/setup-ssl.sh api.<domain> <email>` |
| Compose warns `DOCKER_USER` unset | Set `DOCKER_USER` in the active `.env.<environment>` file; there is no default namespace |

## Escalation and evidence

Capture the failing command, timestamp, container status, relevant log excerpt,
`.active_color`/`.active_version`, and current image tags before changing
state. Record any manual traffic switch or restore in the incident notes.
Monitoring and alert wiring are described in `docs/MONITORING_ALERTING.md`.
