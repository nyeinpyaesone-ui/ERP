#!/usr/bin/env bash
###############################################################################
# ERP SOLUTION — Rollback Wrapper
# Usage: ./scripts/rollback.sh [environment] [version]
#
# Thin wrapper around scripts/deploy-blue-green.sh <environment> <version>
# --rollback. The target version is required (sha-* immutable tag or v* release)
# and is redeployed through the normal blue-green health-check and traffic-switch
# flow, so rollback shares the same Compose project, state files and smoke tests
# as deployment. Mutable tags such as latest are rejected by the deploy script.
###############################################################################

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

case "${1:-}" in
    -h|--help)
        sed -n '2,11p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
        exit 0
        ;;
esac

ENVIRONMENT="${1:-production}"
VERSION="${2:-}"

if [ -z "${VERSION}" ]; then
    echo "Error: rollback requires an explicit version (sha-* or v* release tag)." >&2
    echo "Usage: $0 [environment] [version]" >&2
    exit 1
fi

exec "${SCRIPT_DIR}/deploy-blue-green.sh" "${ENVIRONMENT}" "${VERSION}" --rollback
