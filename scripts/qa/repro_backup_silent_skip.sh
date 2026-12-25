#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

mkdir -p "$TMP/bin" "$TMP/work" "$TMP/out"

cat > "$TMP/bin/docker" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "${DOCKER_CALL_LOG:?}"
if [[ "${1:-}" == "compose" && "${2:-}" == "version" ]]; then
  exit 0
fi
if [[ "${1:-}" == "compose" && "$*" == *"ps postgres"* ]]; then
  printf 'NAME IMAGE COMMAND SERVICE STATUS\n'
  exit 0
fi
exit 0
STUB
chmod +x "$TMP/bin/docker"

set +e
(
  cd "$TMP/work"
  PATH="$TMP/bin:$PATH" DOCKER_CALL_LOG="$TMP/docker-calls.log" \
    bash "$ROOT/scripts/backup.sh" "$TMP/out" production > "$TMP/backup.log" 2>&1
)
rc=$?
set -e

backup_dir="$(find "$TMP/out" -mindepth 1 -maxdepth 1 -type d -name 'erp_backup_production_*' | head -n 1 || true)"

echo "exit_code=$rc"
echo "backup_dir=${backup_dir#"$TMP"/}"
echo "docker_calls:"
cat "$TMP/docker-calls.log"
echo "backup_log_tail:"
tail -n 12 "$TMP/backup.log"

[[ $rc -eq 0 ]] || { echo "Expected exit 0 from the current defective backup.sh, got $rc"; exit 1; }
[[ -n "$backup_dir" && -f "$backup_dir/database.skipped" && ! -f "$backup_dir/database.sql" ]] || {
  echo "Expected database.skipped and no database.sql"
  exit 1
}
grep -q -- '-p production-blue' "$TMP/docker-calls.log" || {
  echo "Expected backup to query project production-blue"
  exit 1
}
grep -q 'Backup Complete!' "$TMP/backup.log" || {
  echo "Expected the misleading Backup Complete message"
  exit 1
}
if grep -qE '(docker|compose|COMPOSE_CMD).* -p ' "$ROOT/scripts/deploy-blue-green.sh"; then
  echo "Deploy script unexpectedly sets a Compose project name"
  exit 1
fi
echo "QA REPRO CONFIRMED: backup.sh exits 0 with database.skipped; deploy-blue-green.sh creates the default erp-solution project while backup queries production-blue."
