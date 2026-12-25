#!/usr/bin/env bash
# Regression check for the QA backup/restore critical finding (AC-9):
# - backup uses the same Compose invocation/project as deploy (no -p override)
# - a stopped database or empty dump exits non-zero
# - failed/incomplete backup directories are never selected by --latest
# - the source archive excludes .env* and ssl/ private keys
# - env template secrets (including SENTRY_DSN / *_DSN) are redacted
# - restore --check validates archives and rejects secret-bearing tars
# - restore --latest filters by environment and skips incomplete dirs
# - restore drill verifies population and fails when tables are missing
# - large archives do not trigger a SIGPIPE false positive
# - installer crontab/TLS config does not contain unquoted paths or wrong domains
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

mkdir -p "$TMP/bin" "$TMP/install/ssl/live/api.example.com" "$TMP/install/src" "$TMP/out"
cat > "$TMP/install/docker-compose.prod.yml" <<'YAML'
services:
  postgres:
    image: postgres:15-alpine
YAML
cat > "$TMP/install/.env.production" <<'ENV'
DB_USER=erp
DB_NAME=erp_solution
DB_PASSWORD=db-secret-value
SECRET_KEY=super-secret-value
STRIPE_SECRET_KEY=sk_live_should_not_leak
SENTRY_DSN=https://public:secret@sentry.example.invalid/1
SMTP_PASSWORD=smtp-should-not-leak
ENVIRONMENT=prod
DOCKER_USER=ci-validation
ENV
echo "console.log('hello')" > "$TMP/install/src/app.js"
echo "TLS PRIVATE KEY" > "$TMP/install/ssl/live/api.example.com/privkey.pem"
echo "TLS CERTIFICATE" > "$TMP/install/ssl/live/api.example.com/fullchain.pem"

cat > "$TMP/bin/docker" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "${DOCKER_CALL_LOG:?}"
if [[ "${1:-}" == "info" ]]; then
  exit 0
fi
if [[ "${1:-}" == "inspect" ]]; then
  if [ "${DB_STATE:-running}" = "running" ]; then echo "true"; else echo "false"; fi
  exit 0
fi
if [[ "${1:-}" == "compose" ]]; then
  if [[ "$*" == *"ps -q postgres"* ]]; then
    echo "postgres-container-id"
    exit 0
  fi
  if [[ "$*" == *"exec -T postgres pg_dump"* ]]; then
    if [ "${DUMP_EMPTY:-false}" = "true" ]; then
      exit 0
    fi
    printf '%s\n' '-- PostgreSQL database dump' 'SELECT 1;'
    exit 0
  fi
  if [[ "$*" == *"psql"* ]]; then
    if [[ "$*" == *"information_schema.tables"* ]]; then
      printf '%s\n' "${DRILL_TABLE_COUNT:-12}"
    elif [[ "$*" == *"alembic_version"* ]]; then
      printf '%s\n' "${DRILL_ALEMBIC_COUNT:-1}"
    else
      printf '%s\n' "CREATE TABLE"
    fi
    exit 0
  fi
fi
exit 0
STUB
chmod +x "$TMP/bin/docker"

run_backup() {
  local log="$1" out="$2"
  set +e
  ERP_DIR="$TMP/install" PATH="$TMP/bin:$PATH" \
    DOCKER_CALL_LOG="$log" DB_STATE="${DB_STATE:-running}" \
    DUMP_EMPTY="${DUMP_EMPTY:-false}" \
    bash "$ROOT/scripts/backup.sh" "$out" production >"$log.stdout" 2>&1
  local rc=$?
  set -e
  return $rc
}

# 1) Successful backup path.
if ! run_backup "$TMP/docker-calls.log" "$TMP/out"; then
  echo "Expected backup to succeed while database is running"
  cat "$TMP/docker-calls.log.stdout"
  exit 1
fi
backup_dir="$(find "$TMP/out" -mindepth 1 -maxdepth 1 -type d -name 'erp_backup_production_*' | head -n1)"
[ -n "$backup_dir" ] || { echo "No backup directory produced"; exit 1; }
[ -s "$backup_dir/database.sql" ] || { echo "database.sql missing or empty"; exit 1; }
[ ! -f "$backup_dir/database.skipped" ] || { echo "silent skip file must not exist"; exit 1; }
grep -q -- '--env-file' "$TMP/docker-calls.log" || { echo "backup did not pass deployment env file"; exit 1; }
if grep -E '^compose ' "$TMP/docker-calls.log" | grep -Eq '(^| )-p( |$)'; then
  echo "backup must not override the Compose project with -p"
  cat "$TMP/docker-calls.log"
  exit 1
fi
grep -q -- 'pg_dump' "$TMP/docker-calls.log" || { echo "pg_dump was not invoked"; exit 1; }

# Permissions and secret redaction.
[ "$(stat -c %a "$backup_dir")" = "700" ] || { echo "backup directory mode is not 700"; exit 1; }
[ "$(stat -c %a "$backup_dir/database.sql")" = "600" ] || { echo "dump mode is not 600"; exit 1; }
if grep -q 'super-secret-value\|sk_live_should_not_leak\|db-secret-value\|secret@sentry\|smtp-should-not-leak' "$backup_dir/env.template" "$backup_dir/manifest.txt"; then
  echo "secret leaked into env.template/manifest"
  exit 1
fi
grep -q '^SECRET_KEY=REDACTED$' "$backup_dir/env.template" || { echo "SECRET_KEY was not redacted"; exit 1; }
grep -q '^SENTRY_DSN=REDACTED$' "$backup_dir/env.template" || { echo "SENTRY_DSN was not redacted"; exit 1; }
grep -q '^SMTP_PASSWORD=REDACTED$' "$backup_dir/env.template" || { echo "SMTP_PASSWORD was not redacted"; exit 1; }

# Source archive must not contain env files or TLS private keys.
listing="$(tar -tzf "$backup_dir/source_code.tar.gz")"
if printf '%s\n' "$listing" | grep -Eq '(^|/)\.env(\.|$)|(^|/)ssl/|privkey\.pem$'; then
  echo "source archive leaked env or TLS files:"
  printf '%s\n' "$listing" | grep -E '(^|/)\.env(\.|$)|(^|/)ssl/|privkey\.pem$'
  exit 1
fi
printf '%s\n' "$listing" | grep -q 'src/app.js' || { echo "source archive missing source file"; exit 1; }

# 2) Stopped database must fail non-zero (never "Backup Complete!").
if DB_STATE=stopped run_backup "$TMP/docker-stopped.log" "$TMP/out-stopped"; then
  echo "backup exited 0 while database was stopped"
  exit 1
fi
if find "$TMP/out-stopped" -name 'database.skipped' 2>/dev/null | grep -q .; then
  echo "stopped database still wrote database.skipped"
  exit 1
fi
if find "$TMP/out-stopped" -mindepth 1 -maxdepth 1 -name 'erp_backup_*' | grep -q .; then
  echo "failed backup left a publishable backup directory"
  exit 1
fi
if grep -q 'Backup Complete!' "$TMP/docker-stopped.log.stdout"; then
  echo "stopped database printed misleading Backup Complete!"
  exit 1
fi

# 3) Empty dump must fail non-zero and publish nothing.
if DUMP_EMPTY=true run_backup "$TMP/docker-empty.log" "$TMP/out-empty"; then
  echo "backup accepted an empty pg_dump output"
  exit 1
fi
if find "$TMP/out-empty" -mindepth 1 -maxdepth 1 -name 'erp_backup_*' 2>/dev/null | grep -q .; then
  echo "empty dump left a publishable backup directory"
  exit 1
fi

# 4) --check validates the archive and rejects a secret-bearing tar.
bash "$ROOT/scripts/restore.sh" "$backup_dir" production --check
bad="$TMP/bad-backup"
mkdir -p "$bad"
printf '%s\n' '-- PostgreSQL database dump' > "$bad/database.sql"
tar -czf "$bad/source_code.tar.gz" -C "$TMP/install" .env.production
if bash "$ROOT/scripts/restore.sh" "$bad" production --check; then
  echo "restore --check accepted an archive containing .env.production"
  exit 1
fi

# 5) --latest filters by environment and skips incomplete directories.
mkdir -p "$TMP/install/backups"
cp -a "$backup_dir" "$TMP/install/backups/"
staging_dir="$TMP/install/backups/erp_backup_staging_29990101_000000"
mkdir -p "$staging_dir"
cp "$backup_dir/database.sql" "$staging_dir/database.sql"
incomplete="$TMP/install/backups/erp_backup_production_29990101_000000"
mkdir -p "$incomplete"
touch "$incomplete/database.sql"
out="$(ERP_DIR="$TMP/install" bash "$ROOT/scripts/restore.sh" --latest production --check 2>&1)"
case "$out" in
  *"$(basename "$backup_dir")"*) ;;
  *) echo "--latest production did not select the complete production backup: $out"; exit 1 ;;
esac
out_staging="$(ERP_DIR="$TMP/install" bash "$ROOT/scripts/restore.sh" --latest staging --check 2>&1)"
case "$out_staging" in
  *"$(basename "$staging_dir")"*) ;;
  *) echo "--latest staging did not select the staging backup: $out_staging"; exit 1 ;;
esac

# 6) Restore drill into a separate database verifies table population.
drill_log="$TMP/docker-drill.log"
if ! ERP_DIR="$TMP/install" PATH="$TMP/bin:$PATH" DOCKER_CALL_LOG="$drill_log" \
    DRILL_TABLE_COUNT=12 DRILL_ALEMBIC_COUNT=1 \
    bash "$ROOT/scripts/restore.sh" "$backup_dir" production --database erp_restore_drill >"$TMP/drill.out" 2>&1; then
  echo "restore drill failed on a populated dump"
  cat "$TMP/drill.out"
  exit 1
fi
grep -Fq 'CREATE DATABASE "erp_restore_drill"' "$drill_log" || { echo "restore drill did not target isolated database"; cat "$drill_log"; exit 1; }
if grep -Fq 'DROP DATABASE IF EXISTS "erp_solution"' "$drill_log"; then
  echo "restore drill dropped the production database"
  exit 1
fi
if ERP_DIR="$TMP/install" PATH="$TMP/bin:$PATH" DOCKER_CALL_LOG="$TMP/docker-drill-empty.log" \
    DRILL_TABLE_COUNT=0 DRILL_ALEMBIC_COUNT=0 \
    bash "$ROOT/scripts/restore.sh" "$backup_dir" production --database erp_restore_drill >"$TMP/drill-empty.out" 2>&1; then
  echo "restore drill accepted an empty database"
  exit 1
fi

# 7) Large archive: listing to a file must not fail with SIGPIPE under pipefail.
large="$TMP/large-backup"
mkdir -p "$large"
cp "$backup_dir/database.sql" "$large/database.sql"
mkdir -p "$TMP/large-src"
for i in $(seq 1 1200); do : > "$TMP/large-src/file-$i.txt"; done
tar -czf "$large/source_code.tar.gz" -C "$TMP/large-src" .
bash "$ROOT/scripts/restore.sh" "$large" production --check >/dev/null

# 8) Static installer/TLS checks: two-domain SAN config and quoted cron paths.
grep -q 'app.${domain}' "$ROOT/install.sh" || { echo "installer does not include app domain"; exit 1; }
if grep -Eq 'cd /opt/erp-solution|mkdir -p /tmp/erp-deploy' "$ROOT/install.sh"; then
  echo "installer contains hardcoded unsafe path"
  exit 1
fi
grep -q "erp_render_ssl_conf \"api.\${domain}\" \"app.\${domain}\"" "$ROOT/install.sh" || { echo "installer does not render both TLS domains"; exit 1; }
grep -q 'erp_render_ssl_conf' "$ROOT/scripts/setup-ssl.sh" || { echo "setup-ssl does not reuse shared TLS renderer"; exit 1; }
# cron entries must quote the install directory when interpolated
if grep -E 'cron|^0 2|^30 3' "$ROOT/install.sh" | grep -q 'cd [^"]*${ERP_DIR}'; then
  echo "backup cron cd path is unquoted"
  exit 1
fi
for script in backup.sh restore.sh lib.sh deploy-blue-green.sh setup-ssl.sh notify.sh; do
  bash -n "$ROOT/scripts/$script" || { echo "syntax error in scripts/$script"; exit 1; }
done
bash -n "$ROOT/install.sh" || { echo "syntax error in install.sh"; exit 1; }

echo "QA backup/restore regression checks passed."
