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
    # Only complete, non-empty backups for the requested environment qualify.
    find "${ERP_DIR}/backups" -mindepth 1 -maxdepth 1 -type d \
        -name "erp_backup_${ENVIRONMENT}_*" 2>/dev/null |
        sort |
        while IFS= read -r candidate; do
            [ -s "${candidate}/database.sql" ] && printf '%s\n' "${candidate}"
        done > "${TMPDIR:-/tmp}/erp-restore-candidates.$$" || true
    BACKUP_DIR="$(tail -n1 "${TMPDIR:-/tmp}/erp-restore-candidates.$$" 2>/dev/null || true)"
    rm -f "${TMPDIR:-/tmp}/erp-restore-candidates.$$"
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
    # List to a file first: `tar | grep -q` exits early on a match, tar then
    # receives SIGPIPE, and pipefail turns a successful check into a failure on
    # large archives.
    listing_file="${TMPDIR:-/tmp}/erp-restore-tar-list.$$"
    trap 'rm -f "${listing_file}"' EXIT
    if ! tar -tzf "${SOURCE_ARCHIVE}" > "${listing_file}" 2>/dev/null; then
        erp_die "source_code.tar.gz is not a valid tar archive"
    fi
    if grep -Eq '(^|/)\.env(\.|$)|(^|/)ssl/|privkey\.pem$' "${listing_file}"; then
        erp_die "source_code.tar.gz contains secret-bearing files (.env*/ssl/private keys)"
    fi
    rm -f "${listing_file}"
    trap - EXIT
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

IN_PLACE=false
if [ -n "${TARGET_DB}" ]; then
    # Restore drill into a separate database; leave the production DB online.
    compose exec -T postgres psql -U "${DB_USER}" -d postgres -v ON_ERROR_STOP=1 \
        -c "DROP DATABASE IF EXISTS \"${TARGET}\";" \
        -c "CREATE DATABASE \"${TARGET}\";"
else
    # In-place restore: stop both colours first so no app writes during restore.
    compose stop backend frontend >/dev/null 2>&1 || true
    compose --profile blue-green stop backend-green frontend-green >/dev/null 2>&1 || true
    IN_PLACE=true
    compose exec -T postgres psql -U "${DB_USER}" -d postgres -v ON_ERROR_STOP=1 \
        -c "SELECT pg_terminate_backend(pid) FROM pg_stat_activity WHERE datname = '${TARGET}' AND pid <> pg_backend_pid();" \
        -c "DROP DATABASE IF EXISTS \"${TARGET}\";" \
        -c "CREATE DATABASE \"${TARGET}\";"
fi

erp_step "Restoring ${DUMP_FILE} into database ${TARGET}"
compose exec -T postgres psql -U "${DB_USER}" -d "${TARGET}" -v ON_ERROR_STOP=1 < "${DUMP_FILE}"

erp_step "Verifying restored database is populated"
table_count="$(compose exec -T postgres psql -U "${DB_USER}" -d "${TARGET}" -Atq \
    -c "SELECT count(*) FROM information_schema.tables WHERE table_schema = 'public' AND table_type = 'BASE TABLE';" 2>/dev/null | tr -d '[:space:]' || true)"
case "${table_count}" in
    ''|*[!0-9]*) erp_die "Restore verification failed: could not count restored tables" ;;
esac
if [ "${table_count}" -lt 1 ]; then
    erp_die "Restore verification failed: database ${TARGET} has no tables"
fi
alembic_version="$(compose exec -T postgres psql -U "${DB_USER}" -d "${TARGET}" -Atq \
    -c "SELECT count(*) FROM alembic_version;" 2>/dev/null | tr -d '[:space:]' || true)"
case "${alembic_version}" in
    ''|*[!0-9]*) erp_die "Restore verification failed: alembic_version table is missing or unreadable" ;;
esac
if [ "${alembic_version}" -lt 1 ]; then
    erp_die "Restore verification failed: no migration revision recorded in ${TARGET}"
fi
erp_success "Restore verified: ${table_count} tables, migration revision present"

if [ "${IN_PLACE}" = true ]; then
    erp_step "Running Alembic migrations after restore"
    compose run --rm --no-deps backend alembic upgrade head
    erp_step "Restarting application services"
    active_color="$(cat "${ERP_DIR}/.active_color" 2>/dev/null || echo blue)"
    case "${active_color}" in
        green)
            compose --profile blue-green up -d backend-green frontend-green
            ;;
        *)
            compose up -d backend frontend
            ;;
    esac
fi

erp_success "Restore complete (${BACKUP_DIR} -> ${TARGET})"
