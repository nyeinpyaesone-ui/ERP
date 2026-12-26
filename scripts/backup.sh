#!/usr/bin/env bash
###############################################################################
# ERP SOLUTION — Backup Script
# Usage: ./scripts/backup.sh [output_dir] [environment]
#   environment: production (default) | staging
#
# Writes the database dump, a secret-free source archive, a redacted env
# template and a manifest into a mode-700 directory. Exits non-zero if the
# PostgreSQL container is not running or the dump cannot be produced. The
# backup is staged in a temporary directory and only renamed into place after
# every step succeeds, so --latest never selects a failed/incomplete backup.
###############################################################################

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib.sh
. "${SCRIPT_DIR}/lib.sh"

OUTPUT_DIR="${1:-${ERP_DIR}/backups}"
ENVIRONMENT="${2:-production}"
TIMESTAMP=$(date +%Y%m%d_%H%M%S)
BACKUP_NAME="erp_backup_${ENVIRONMENT}_${TIMESTAMP}"
BACKUP_PATH="${OUTPUT_DIR}/${BACKUP_NAME}"
WORK_PATH="${OUTPUT_DIR}/.${BACKUP_NAME}.tmp.$$"

notify_event() {
    local status="$1" details="$2" script="${SCRIPT_DIR}/notify.sh"
    [ -x "${script}" ] || return 0
    bash "${script}" backup "${ENVIRONMENT}" "${TIMESTAMP}" "${status}" "${details}" >/dev/null 2>&1 || true
}

cleanup() {
    local rc=$?
    rm -rf "${WORK_PATH}" 2>/dev/null || true
    if [ "${rc}" -ne 0 ]; then
        notify_event failure "backup failed (exit ${rc})"
    fi
    exit "${rc}"
}
on_error() {
    local rc=$?
    echo "Error: backup aborted at line ${BASH_LINENO[0]} (exit ${rc})" >&2
    exit "${rc}"
}
trap cleanup EXIT
trap on_error ERR

case "${ENVIRONMENT}" in
    production|staging) ;;
    *) echo "Error: environment must be 'production' or 'staging' (got '${ENVIRONMENT}')" >&2; exit 1 ;;
esac

erp_require_docker
erp_require_cmd tar

# Resolve the same env file the deployment target uses; never source it as shell.
DEPLOY_TARGET_ENVIRONMENT="${ENVIRONMENT}"
if ! erp_detect_env_file; then
    echo "Error: missing environment file for ${ENVIRONMENT} (expected ${ERP_DIR}/.env.${ENVIRONMENT})" >&2
    exit 1
fi
erp_load_env "${ERP_ENV_FILE}"
export ERP_ENV_FILE

COMPOSE_FILE="${ERP_COMPOSE_FILE}"
if [ ! -f "${COMPOSE_FILE}" ]; then
    echo "Error: compose file not found: ${COMPOSE_FILE}" >&2
    exit 1
fi

compose() {
    # Deliberately no -p: this must resolve the same default project as
    # scripts/deploy-blue-green.sh, which uses --env-file + -f with no -p.
    ${ERP_COMPOSE_CMD} --env-file "${ERP_ENV_FILE}" -f "${COMPOSE_FILE}" "$@"
}

umask 077
mkdir -p "${OUTPUT_DIR}"
chmod 700 "${OUTPUT_DIR}"

echo "=========================================="
echo "  ERP SOLUTION Backup (${ENVIRONMENT})"
echo "=========================================="
echo "  Destination: ${BACKUP_PATH}"
echo ""

rm -rf "${WORK_PATH}"
mkdir -p "${WORK_PATH}"
chmod 700 "${WORK_PATH}"

# PostgreSQL backup. A missing/stopped database is a failed backup, never a
# silent success: the schedule/alerting must see a non-zero exit.
echo "[1/4] Backing up database..."
postgres_id="$(compose ps -q postgres 2>/dev/null | head -n1 || true)"
if [ -z "${postgres_id}" ] || [ "$(docker inspect -f '{{.State.Running}}' "${postgres_id}" 2>/dev/null || true)" != "true" ]; then
    echo "Error: PostgreSQL container is not running for the ${ENVIRONMENT} stack" >&2
    exit 1
fi

DB_USER="${DB_USER:-erp}"
DB_NAME="${DB_NAME:-erp_solution}"
DUMP_TMP="${WORK_PATH}/database.sql.tmp"
if ! compose exec -T postgres pg_dump -U "${DB_USER}" "${DB_NAME}" > "${DUMP_TMP}"; then
    rm -f "${DUMP_TMP}"
    echo "Error: pg_dump failed for ${DB_NAME}" >&2
    exit 1
fi
if [ ! -s "${DUMP_TMP}" ]; then
    rm -f "${DUMP_TMP}"
    echo "Error: pg_dump produced an empty dump for ${DB_NAME}" >&2
    exit 1
fi
if ! grep -q 'PostgreSQL database dump' "${DUMP_TMP}"; then
    rm -f "${DUMP_TMP}"
    echo "Error: pg_dump output does not look like a SQL dump" >&2
    exit 1
fi
mv "${DUMP_TMP}" "${WORK_PATH}/database.sql"
chmod 600 "${WORK_PATH}/database.sql"
echo "  ✓ Database backed up"

# Source code archive. Never include secrets, TLS keys, runtime data or VCS.
echo "[2/4] Backing up source code..."
tar -czf "${WORK_PATH}/source_code.tar.gz" \
    -C "${ERP_DIR}" \
    --exclude='.git' \
    --exclude='node_modules' \
    --exclude='venv' \
    --exclude='__pycache__' \
    --exclude='*.pyc' \
    --exclude='.env' \
    --exclude='.env.*' \
    --exclude='.env*' \
    --exclude='ssl' \
    --exclude='backups' \
    --exclude='logs' \
    --exclude='.ship' \
    . 2>/dev/null
chmod 600 "${WORK_PATH}/source_code.tar.gz"
echo "  ✓ Source code backed up (secrets and TLS keys excluded)"

# Environment template with secret values redacted.
echo "[3/4] Backing up environment template (without secrets)..."
if [ -f "${ERP_ENV_FILE}" ]; then
    sed -E 's/^([A-Za-z_][A-Za-z0-9_]*(PASS|PASSWD|PASSWORD|SECRET|TOKEN|KEY|DSN|CREDENTIAL|WEBHOOK|AUTH|SIGNATURE)[A-Za-z0-9_]*)=.*/\1=REDACTED/' \
        "${ERP_ENV_FILE}" > "${WORK_PATH}/env.template"
    chmod 600 "${WORK_PATH}/env.template"
    echo "  ✓ Environment template backed up (secrets redacted)"
else
    echo "Error: environment file missing: ${ERP_ENV_FILE}" >&2
    exit 1
fi

# Backups contain a full database dump; keep the manifest free of secrets.
echo "[4/4] Creating backup manifest..."
cat > "${WORK_PATH}/manifest.txt" <<MANIFEST
ERP SOLUTION Backup
======================
Date: $(date -u '+%Y-%m-%d %H:%M:%S UTC')
Environment: ${ENVIRONMENT}
Version: $(git -C "${ERP_DIR}" describe --tags --always 2>/dev/null || echo "unknown")
Commit: $(git -C "${ERP_DIR}" rev-parse HEAD 2>/dev/null || echo "unknown")
Branch: $(git -C "${ERP_DIR}" branch --show-current 2>/dev/null || echo "unknown")

Contents:
- source_code.tar.gz (source archive; excludes .env*, ssl/, backups, logs, .git)
- database.sql (PostgreSQL plain SQL dump)
- env.template (environment template with secret values redacted)
MANIFEST
chmod 600 "${WORK_PATH}/manifest.txt"
chmod 700 "${WORK_PATH}"
echo "  ✓ Manifest created"

# Publish atomically only after every artifact exists.
rm -rf "${BACKUP_PATH}"
mv "${WORK_PATH}" "${BACKUP_PATH}"

echo ""
echo "=========================================="
echo "  Backup Complete!"
echo "  Location: ${BACKUP_PATH}"
echo "=========================================="
notify_event success "backup completed: ${BACKUP_PATH}"
