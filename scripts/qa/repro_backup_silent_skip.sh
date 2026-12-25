#!/usr/bin/env bash
# Regression check for the QA backup/restore critical finding (AC-9):
# - backup uses the same Compose invocation/project as deploy (no -p override)
# - a stopped database or empty dump exits non-zero
# - the source archive excludes .env* and ssl/ private keys
# - env template secrets are redacted and backup permissions are private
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
if grep -qE ' compose .* -p ' "$TMP/docker-calls.log"; then
  echo "backup must not override the Compose project with -p"
  cat "$TMP/docker-calls.log"
  exit 1
fi
grep -q -- 'pg_dump' "$TMP/docker-calls.log" || { echo "pg_dump was not invoked"; exit 1; }

# Permissions and secret redaction.
[ "$(stat -c %a "$backup_dir")" = "700" ] || { echo "backup directory mode is not 700"; exit 1; }
[ "$(stat -c %a "$backup_dir/database.sql")" = "600" ] || { echo "dump mode is not 600"; exit 1; }
if grep -q 'super-secret-value\|sk_live_should_not_leak\|db-secret-value' "$backup_dir/env.template" "$backup_dir/manifest.txt"; then
  echo "secret leaked into env.template/manifest"
  exit 1
fi
grep -q '^SECRET_KEY=REDACTED$' "$backup_dir/env.template" || { echo "SECRET_KEY was not redacted"; exit 1; }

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
if grep -q 'Backup Complete!' "$TMP/docker-stopped.log.stdout"; then
  echo "stopped database printed misleading Backup Complete!"
  exit 1
fi

# 3) Empty dump must fail non-zero.
if DUMP_EMPTY=true run_backup "$TMP/docker-empty.log" "$TMP/out-empty"; then
  echo "backup accepted an empty pg_dump output"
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

echo "QA backup/restore regression checks passed."
