#!/usr/bin/env bash
###############################################################################
# ERP SOLUTION — Restore Script
# Usage:
#   ./scripts/restore.sh <backup_dir> [environment]
#   ./scripts/restore.sh --latest [environment]
#   ./scripts/restore.sh <backup_dir> [environment] --database <name>
#   ./scripts/restore.sh <backup_dir> [environment] --check
#
# Restores database.sql using the same Compose invocation as the backup and
# deploy scripts (no -p override). --database restores into a separate
# database for restore drills without touching production data. --check only
# validates the backup contents and exits non-zero on missing/invalid files.
###############################################################################

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib.sh
. "${SCRIPT_DIR}/lib.sh"

usage() {
    erp_help "${BASH_SOURCE[0]}"
}

BACKUP_DIR=""
ENVIRONMENT="production"
TARGET_DB=""
CHECK_ONLY=false
LATEST=false

while [ $# -gt 0 ]; do
    case "$1" in
        --latest) LATEST=true ;;
        --check) CHECK_ONLY=true ;;
        --database)
            shift
            [ $# -gt 0 ] || erp_die "--database requires a name"
            TARGET_DB="$1"
            ;;
        --help|-h) usage; exit 0 ;;
        -*)
            erp_die "Unknown option: $1"
            ;;
        *)
            if [ "$1" = "production" ] || [ "$1" = "staging" ]; then
                ENVIRONMENT="$1"
            elif [ -z "${BACKUP_DIR}" ]; then
                BACKUP_DIR="$1"
            else
                erp_die "Unexpected argument: $1"
            fi
            ;;
    esac
    shift
done

case "${ENVIRONMENT}" in
    production|staging) ;;
    *) erp_die "Environment must be production or staging" ;;
esac

if [ "${LATEST}" = true ]; then
    BACKUP_DIR="$(find "${ERP_DIR}/backups" -mindepth 1 -maxdepth 1 -type d -name 'erp_backup_*' 2>/dev/null | sort | tail -n1 || true)"
fi
if [ -z "${BACKUP_DIR}" ] || [ ! -d "${BACKUP_DIR}" ]; then
    erp_die "Backup directory not found. Pass a backup dir or --latest."
fi

DUMP_FILE="${BACKUP_DIR}/database.sql"
SOURCE_ARCHIVE="${BACKUP_DIR}/source_code.tar.gz"
[ -s "${DUMP_FILE}" ] || erp_die "Missing or empty database dump: ${DUMP_FILE}"
grep -q 'PostgreSQL database dump' "${DUMP_FILE}" \
    || erp_die "database.sql does not look like a pg_dump SQL file: ${DUMP_FILE}"
if [ -f "${SOURCE_ARCHIVE}" ]; then
    if tar -tzf "${SOURCE_ARCHIVE}" 2>/dev/null | grep -Eq '(^|/)\.env(\.|$)|(^|/)ssl/|privkey\.pem$'; then
        erp_die "source_code.tar.gz contains secret-bearing files (.env*/ssl/private keys)"
    fi
fi

if [ "${CHECK_ONLY}" = true ]; then
    erp_success "Backup check passed: ${BACKUP_DIR}"
    exit 0
fi

erp_require_docker
DEPLOY_TARGET_ENVIRONMENT="${ENVIRONMENT}"
erp_detect_env_file || erp_die "Missing environment file for ${ENVIRONMENT}"
erp_load_env "${ERP_ENV_FILE}"
export ERP_ENV_FILE

COMPOSE_FILE="${ERP_COMPOSE_FILE}"
[ -f "${COMPOSE_FILE}" ] || erp_die "Compose file not found: ${COMPOSE_FILE}"

compose() {
    # Match deploy/backup: no -p override, so the default project is shared.
    ${ERP_COMPOSE_CMD} --env-file "${ERP_ENV_FILE}" -f "${COMPOSE_FILE}" "$@"
}

postgres_id="$(compose ps -q postgres 2>/dev/null | head -n1 || true)"
if [ -z "${postgres_id}" ] || [ "$(docker inspect -f '{{.State.Running}}' "${postgres_id}" 2>/dev/null || true)" != "true" ]; then
    erp_die "PostgreSQL container is not running for the ${ENVIRONMENT} stack"
fi

DB_USER="${DB_USER:-erp}"
DB_NAME="${DB_NAME:-erp_solution}"
TARGET="${TARGET_DB:-${DB_NAME}}"
case "${DB_USER}" in *[!A-Za-z0-9_]*|'') erp_die "Invalid DB_USER" ;; esac
case "${TARGET}" in *[!A-Za-z0-9_]*|'') erp_die "Invalid database name" ;; esac

RECREATE=false
if [ -n "${TARGET_DB}" ]; then
    # Restore drill into a separate database; leave the production DB online.
    compose exec -T postgres psql -U "${DB_USER}" -d postgres -v ON_ERROR_STOP=1 \
        -c "DROP DATABASE IF EXISTS \"${TARGET}\";" \
        -c "CREATE DATABASE \"${TARGET}\";"
else
    # In-place restore: stop both colours first so no app writes during restore.
    compose stop backend frontend >/dev/null 2>&1 || true
    compose --profile blue-green stop backend-green frontend-green >/dev/null 2>&1 || true
    RECREATE=true
    compose exec -T postgres psql -U "${DB_USER}" -d postgres -v ON_ERROR_STOP=1 \
        -c "SELECT pg_terminate_backend(pid) FROM pg_stat_activity WHERE datname = '${TARGET}' AND pid <> pg_backend_pid();" \
        -c "DROP DATABASE IF EXISTS \"${TARGET}\";" \
        -c "CREATE DATABASE \"${TARGET}\";"
fi

erp_step "Restoring ${DUMP_FILE} into database ${TARGET}"
compose exec -T postgres psql -U "${DB_USER}" -d "${TARGET}" -v ON_ERROR_STOP=1 < "${DUMP_FILE}"

if [ "${RECREATE}" = true ]; then
    erp_step "Running Alembic migrations after restore"
    compose run --rm --no-deps backend alembic upgrade head
    erp_step "Restarting application services"
    compose up -d backend frontend
fi

erp_success "Restore complete (${BACKUP_DIR} -> ${TARGET})"
