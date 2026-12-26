# Monitoring & Alerting

ERP SOLUTION exposes health/readiness endpoints and Prometheus metrics, runs a
scheduled GitHub Actions production probe, and can notify Slack, Discord,
Teams, or email from CI/deploy/backup/monitoring scripts.

## Health and readiness endpoints

Nginx proxies these on the public host (and the backend exposes `/api/v1/...`
aliases):

| Endpoint | Meaning | Expected body |
|---|---|---|
| `GET /health` | Process liveness | `{"status":"healthy"}` |
| `GET /ready` | PostgreSQL + Redis dependency check | `{"status":"ready","checks":{"database":"ok","redis":"ok"}}` or `{"status":"not_ready",...}` |
| `GET /metrics` | Prometheus exposition format | Prometheus metrics text |

`/ready` returns HTTP `200` even when a dependency fails; alerting must inspect
the JSON `status` field, not just the HTTP status code. Container healthchecks
in `docker-compose.prod.yml` probe `/ready` with Python's stdlib `urllib`.
Deployment smoke tests in `scripts/deploy-blue-green.sh` call `/health`,
`/ready`, and `/` from inside the backend container before and after traffic
switches.

## Scheduled production probe (GitHub Actions)

`.github/workflows/monitoring.yml` runs every 15 minutes (and on manual
`workflow_dispatch`). It probes:

- `https://${PRODUCTION_DOMAIN}/health` and expects `status == "healthy"`
- `https://${PRODUCTION_DOMAIN}/ready` and expects `status == "ready"`

If `PRODUCTION_DOMAIN` (repository variable) is unset the job exits successfully
with a notice and skips probing. On failure it writes a `Production health
alert` section to the workflow step summary, invokes `scripts/notify.sh health
production ... failure ...`, and exits non-zero (the failed scheduled run is
visible in Actions and, if GitHub notifications are configured, to repository
watchers).

GitHub scheduled workflows can be delayed under load; do not treat the 15-minute
interval as a hard SLA. Add an external uptime monitor against the same
`/health` and `/ready` endpoints for stricter detection.

Set `PRODUCTION_DOMAIN` to the public hostname (for example
`erp.example.com`) and ensure the host serves HTTPS with a valid certificate.

## Notification channels

`scripts/notify.sh [event] [environment] [version] [status] [details]` sends to
whichever channels are configured via environment variables:

| Variable | Channel |
|---|---|
| `SLACK_WEBHOOK_URL` | Slack incoming webhook |
| `DISCORD_WEBHOOK_URL` | Discord webhook |
| `TEAMS_WEBHOOK_URL` | Microsoft Teams webhook |
| `EMAIL_RECIPIENTS` | `sendmail`/`mail` (must exist on the runner) |

Store these as **repository-level** GitHub Actions secrets so deploy/rollback
jobs and the environment-less monitoring workflow can read them. See
`docs/GITHUB_SECRETS.md`. The workflows pass them to the notify step; if none
are configured, `notify.sh` logs `No notification channels configured` and
exits successfully. In `monitoring.yml` the notify call is best-effort
(`|| true`) so it cannot mask the probe failure exit code.

The backup script invokes `notify.sh` on success/failure, and CI deploy and
rollback jobs invoke it with the job result. On the host, cron jobs do not read
GitHub secrets; configure host-local webhook environment variables only if you
want host-side backup notifications, otherwise monitor `logs/backup.log` and
`logs/restore-drill.log`.

## What to monitor on the host

- Container status and restart loops:
  `docker compose --env-file .env.production -f docker-compose.prod.yml ps`
- Backend errors: `logs/` for the active color via Compose logs.
- Deploy/rollback logs: `/opt/erp-solution/logs/deploy-*.log`.
- Backup and restore drill logs: `/opt/erp-solution/logs/backup.log`,
  `/opt/erp-solution/logs/restore-drill.log`; confirm the latest complete
  backup directory has a non-empty `database.sql`.
- TLS renewal: `/etc/cron.d/erp-certbot-renewal` (installer) or
  `/opt/erp-solution/scripts/renew-ssl.sh` (setup-ssl.sh) and
  `logs/ssl-setup-*.log` / `logs/ssl-renewal-*.log`.
- Disk usage for Docker volumes, uploads, backups, and nginx logs.

## Metrics

`GET /metrics` is served by the backend (Prometheus client) for scraping by an
external Prometheus/agent. It is protected by the same network exposure as the
backend through nginx; restrict or aggregate it at your edge if metrics should
not be public. Configure your scrape target to use `/metrics` and alert on
request error rates/latency and process health alongside `/ready`.

## Alert response

1. Check `/health`, `/ready`, and the Actions run/step-summary link from the
   alert.
2. Identify the active color (`cat /opt/erp-solution/.active_color`) and inspect
   the active backend and nginx logs.
3. If a recent deploy caused the issue, roll back to the previous immutable tag
   with `scripts/rollback.sh production <tag>` (see
   `docs/OPERATIONS_RUNBOOK.md`).
4. If PostgreSQL/Redis is unhealthy, follow the incident checks in the runbook;
   if data is corrupt/lost, follow `docs/DISASTER_RECOVERY.md`.
5. Record what fired, the timeline, actions taken, and verification evidence.
