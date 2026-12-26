# Disaster Recovery

This runbook covers recovery of the ERP SOLUTION production host from backups,
a corrupted database, or full host loss. It relies on the scripts shipped in
`/opt/erp-solution/scripts/` and the same default Compose project
(`erp-solution`) used by deployment.

## Recovery objectives

Targets are operational goals, not measured guarantees. The automated backup
schedule is daily, so the baseline RPO is up to 24 hours and offsite copies are
required for host/region loss. PostgreSQL point-in-time recovery (WAL archiving)
is not configured by default; see `docs/BACKUP_RESTORE.md` if you add it.

| Scenario | Target RTO | Baseline RPO | Primary procedure |
|---|---|---|---|
| Bad deploy / app failure | 5-15 min | 0 (data untouched) | Blue-green rollback to immutable tag |
| Database restore (host up) | 30-60 min | <= 24h (or since last offsite sync) | `scripts/restore.sh` |
| Single host / disk loss | 1-2 h | <= 24h | Provision host, `install.sh`, restore |
| Region/provider outage | Not covered by default | <= 24h if offsite copies exist | Rebuild in second region from offsite backup |

## Backup prerequisites

1. Backups run from `/opt/erp-solution/backups/erp_backup_<env>_<timestamp>/`
   and are created by `scripts/backup.sh [output_dir] [environment]`.
2. The installer schedules daily production backups at `02:00` and a weekly
   restore drill on Sunday at `03:30` in `/etc/cron.d/erp-backup`. Review
   `/opt/erp-solution/logs/backup.log` and `logs/restore-drill.log`.
3. Copy backups off the host (object storage or a second server) and encrypt
   them at rest. The backup directory itself is mode `700` and contains a full
   database dump; `source_code.tar.gz` excludes `.env*`, `ssl/`, logs, and
   backups, and `env.template` redacts secret values.
4. Also store the runtime `.env.production` (mode `0600`) and TLS private keys
   in your secret manager/escrow: `.env*` and `ssl/` are intentionally excluded
   from the source archive, so a bare host rebuild needs them restored out of
   band or recreated with `install.sh` / `scripts/setup-ssl.sh`.
5. A backup is only complete after its directory contains a non-empty
   `database.sql` starting with `pg_dump` output. `scripts/restore.sh --check`
   validates the dump and rejects archives containing `.env*` or private keys.

## Scenario 1: failed deployment (no data loss)

Roll back to a known-good immutable image tag through the normal blue-green
flow (this does not restore or modify PostgreSQL):

```bash
cd /opt/erp-solution
./scripts/rollback.sh production <sha-*|v* tag>
# or from GitHub Actions: dispatch CI on the release tag with
# rollback_production=<tag> and deploy_production=false
```

If the database migration itself was destructive, stop and use the database
restore procedure below instead of only rolling back the application image.

## Scenario 2: restore the database on an existing host

```bash
cd /opt/erp-solution

# 1. Verify the chosen backup before touching the live database
./scripts/restore.sh /opt/erp-solution/backups/erp_backup_production_YYYYMMDD_HHMMSS production --check

# 2. Test it in a disposable database first (production stays online)
./scripts/restore.sh /opt/erp-solution/backups/erp_backup_production_YYYYMMDD_HHMMSS production \
  --database erp_restore_drill

# 3. In-place restore: stops both app colors, recreates the target database,
#    restores database.sql, verifies tables + alembic_version, runs alembic
#    upgrade head, and restarts the application services for the active color.
./scripts/restore.sh /opt/erp-solution/backups/erp_backup_production_YYYYMMDD_HHMMSS production
# or the newest complete production backup:
./scripts/restore.sh --latest production
```

`restore.sh` requires the PostgreSQL container to be running and uses the
environment file selected by the environment argument. It exits non-zero if
the dump is missing/empty, if the restored database has no tables, or if no
migration revision is present. After restore, verify `/health`, `/ready`, login,
and a core business record before declaring recovery complete.

## Scenario 3: full host rebuild

1. Provision a replacement host with Docker Engine, Docker Compose v2, and
   outbound access to Docker Hub and Let's Encrypt (see
   `docs/END_USER_INSTALL.md`).
2. Clone the repository to `/opt/erp-solution` at the required release tag.
3. Restore or recreate `.env.production` (mode `0600`) with the production
   `DOCKER_USER`, database/Redis credentials, `SECRET_KEY`, and CORS domain.
   Never reuse staging credentials on production.
4. Run the installer (it provisions images, infrastructure, migrations, TLS
   when certbot and DNS are ready, and schedules backups/renewal):

   ```bash
   cd /opt/erp-solution
   sudo ./install.sh <domain> <email>
   ```

5. Copy the latest verified backup directory from offsite storage to
   `/opt/erp-solution/backups/`, keeping mode `700`.
6. Restore the database with `scripts/restore.sh` as in Scenario 2, then
   restart the application stack with Compose and verify `/health`, `/ready`,
   TLS, login, and a core read/write flow.
7. Restore TLS material if DNS/certbot cannot reissue immediately, then run
   `certbot renew --dry-run` and confirm `/etc/cron.d/erp-certbot-renewal` (or
   `scripts/renew-ssl.sh` cron) exists.
8. Confirm `/etc/cron.d/erp-backup` exists and that a fresh backup succeeds
   before closing the incident.

## Scenario 4: Redis or cache loss

Redis holds cache/session-helper data and the JWT revocation denylist.
Restarting an empty Redis invalidates cache entries and revocation history;
users may need to log in again, and previously revoked tokens are no longer
denylisted until reissued. To reset:

```bash
cd /opt/erp-solution
docker compose --env-file .env.production -f docker-compose.prod.yml up -d redis
docker compose --env-file .env.production -f docker-compose.prod.yml ps redis
```

If Redis is unavailable, ordinary token validation fails open with a bounded
retry/backoff while refresh and logout fail closed with HTTP 503. Restore
Redis availability before expecting sessions to behave normally.

## Offsite copy and verification

Copy completed backup directories (not partial directories) to encrypted
offsite storage after each scheduled run or at your chosen interval. Periodically
restore an offsite copy into a non-production host or disposable database and
record the date, backup identifier, operator, and verification result. The
weekly automated restore drill covers the same restore path on the host.

## Related documents

- `docs/BACKUP_RESTORE.md` — backup/restore commands and manual procedures
- `docs/OPERATIONS_RUNBOOK.md` — day-to-day operations and rollback
- `docs/MONITORING_ALERTING.md` — health probes and alert channels
- `docs/BLUE_GREEN_DEPLOYMENT.md` — deployment flow
