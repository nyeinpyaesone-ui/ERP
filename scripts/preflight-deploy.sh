#!/usr/bin/env bash
###############################################################################
# ERP SOLUTION — Pre-deployment Flight Check
# Verifies every deployment artifact is correct BEFORE touching a live host.
# No Docker daemon, no cloud account, no secrets required.
#
# Usage: ./scripts/preflight-deploy.sh
###############################################################################

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"

PASS=0
FAIL=0
WARN=0

ok()   { echo -e "  \033[0;32m[PASS]\033[0m $*"; PASS=$((PASS+1)); }
fail() { echo -e "  \033[0;31m[FAIL]\033[0m $*"; FAIL=$((FAIL+1)); }
warn() { echo -e "  \033[1;33m[WARN]\033[0m $*"; WARN=$((WARN+1)); }
section() { echo ""; echo -e "\033[1;36m==> $*\033[0m"; }

echo "=========================================="
echo "  ERP SOLUTION — Pre-Deploy Flight Check"
echo "  $(date -u '+%Y-%m-%d %H:%M:%S UTC')"
echo "=========================================="

# ---------------------------------------------------------------------------
# 1. Git / repository state
# ---------------------------------------------------------------------------
section "1. Git / repository state"

if git -C "${PROJECT_ROOT}" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
    ok "Git repository present"
else
    fail "Not a git repository"
fi

if [ -z "$(git -C "${PROJECT_ROOT}" status --porcelain)" ]; then
    ok "Working tree clean"
else
    warn "Working tree has uncommitted changes"
fi

BRANCH="$(git -C "${PROJECT_ROOT}" branch --show-current 2>/dev/null || echo unknown)"
echo "    Current branch: ${BRANCH}"

REMOTE="$(git -C "${PROJECT_ROOT}" remote get-url origin 2>/dev/null || echo none)"
echo "    Remote: ${REMOTE}"

if git -C "${PROJECT_ROOT}" rev-parse origin/main >/dev/null 2>&1; then
    LOCAL_SHA="$(git -C "${PROJECT_ROOT}" rev-parse HEAD)"
    REMOTE_SHA="$(git -C "${PROJECT_ROOT}" rev-parse origin/main)"
    if [ "${LOCAL_SHA}" = "${REMOTE_SHA}" ]; then
        ok "Local HEAD == origin/main (${LOCAL_SHA:0:12})"
    else
        warn "Local HEAD (${LOCAL_SHA:0:12}) != origin/main (${REMOTE_SHA:0:12}) — push or fetch first"
    fi
else
    warn "origin/main not found locally — run git fetch"
fi

# ---------------------------------------------------------------------------
# 2. Ship pipeline state
# ---------------------------------------------------------------------------
section "2. Ship pipeline state"

STATE_FILE="${PROJECT_ROOT}/.ship/state.yml"
if [ -f "${STATE_FILE}" ]; then
    ok "Ship state file present"
    CURRENT_PHASE="$(grep '^current_phase:' "${STATE_FILE}" | awk '{print $2}' | tr -d "'" || echo unknown)"
    LAST_COMPLETED="$(grep '^last_completed_phase:' "${STATE_FILE}" | awk '{print $2}' | tr -d "'" || echo unknown)"
    echo "    current_phase: ${CURRENT_PHASE}"
    echo "    last_completed_phase: ${LAST_COMPLETED}"
    if [ "${LAST_COMPLETED}" = "6" ]; then
        ok "Phase 6 (prod_prep) is complete — phase 7 (provision) is next"
    else
        warn "Last completed phase is ${LAST_COMPLETED}, expected 6"
    fi
else
    fail "Ship state file missing: ${STATE_FILE}"
fi

GATE_FILE="${PROJECT_ROOT}/.ship/gates/6_prod_prep.md"
if [ -f "${GATE_FILE}" ]; then
    ok "Phase-6 gate scorecard present"
else
    fail "Phase-6 gate scorecard missing: ${GATE_FILE}"
fi

PACK_FILE="${PROJECT_ROOT}/.ship/context/*/7-provision.yml"
PACK_COUNT="$(ls ${PACK_FILE} 2>/dev/null | wc -l)"
if [ "${PACK_COUNT}" -ge 1 ]; then
    ok "Phase-7 context pack present (${PACK_COUNT} pack(s))"
else
    fail "Phase-7 context pack missing — run: python3 /home/devuser/.config/opencode/ship-plugin/scripts/context_builder.py build 7 ."
fi

# ---------------------------------------------------------------------------
# 3. Shell script syntax (all 14 deploy/ops scripts)
# ---------------------------------------------------------------------------
section "3. Shell script syntax"

SCRIPTS=(
    "scripts/deploy-blue-green.sh"
    "scripts/lib.sh"
    "scripts/backup.sh"
    "scripts/restore.sh"
    "scripts/rollback.sh"
    "scripts/setup-production.sh"
    "scripts/setup-deploy.sh"
    "scripts/setup-ssl.sh"
    "scripts/health-check.sh"
    "scripts/configure-github-actions.sh"
    "scripts/notify.sh"
    "scripts/verify-push.sh"
    "scripts/repo-guard.sh"
    "scripts/preflight-deploy.sh"
)

for s in "${SCRIPTS[@]}"; do
    if [ -f "${PROJECT_ROOT}/${s}" ]; then
        if bash -n "${PROJECT_ROOT}/${s}" 2>/dev/null; then
            ok "${s} syntax OK"
        else
            fail "${s} syntax ERROR"
        fi
    else
        fail "${s} missing"
    fi
done

# ---------------------------------------------------------------------------
# 4. Compose files (syntax only — no Docker daemon needed for structure check)
# ---------------------------------------------------------------------------
section "4. Compose file structure"

for cf in docker-compose.prod.yml docker-compose.yml; do
    if [ -f "${PROJECT_ROOT}/${cf}" ]; then
        # Structural checks without Docker: image pins, profiles, env vars
        if grep -q '@sha256:' "${PROJECT_ROOT}/${cf}"; then
            ok "${cf}: images are digest-pinned (immutable)"
        else
            warn "${cf}: no digest-pinned images found — images may be mutable"
        fi
        if grep -q 'profiles:' "${PROJECT_ROOT}/${cf}" 2>/dev/null; then
            ok "${cf}: blue-green profiles declared"
        fi
        if grep -q 'ENVIRONMENT:' "${PROJECT_ROOT}/${cf}" 2>/dev/null; then
            ok "${cf}: ENVIRONMENT interpolated from env file"
        fi
    else
        fail "${cf} missing"
    fi
done

# ---------------------------------------------------------------------------
# 5. Nginx configuration
# ---------------------------------------------------------------------------
section "5. Nginx configuration"

NGINX_FILES=(
    "nginx.conf"
    "nginx/upstream-blue.conf"
    "nginx/upstream-green.conf"
    "nginx/upstream-active.conf"
    "nginx/ssl.conf"
)
for nf in "${NGINX_FILES[@]}"; do
    if [ -f "${PROJECT_ROOT}/${nf}" ]; then
        ok "${nf} present"
    else
        fail "${nf} missing"
    fi
done

# upstream-active should include exactly one color initially
ACTIVE_INCLUDE="$(grep 'include.*upstream-' "${PROJECT_ROOT}/nginx/upstream-active.conf" 2>/dev/null || true)"
echo "    upstream-active includes: ${ACTIVE_INCLUDE}"

# ---------------------------------------------------------------------------
# 6. Environment templates
# ---------------------------------------------------------------------------
section "6. Environment templates"

for et in .env.example .env.production.template .env.staging.template backend/.env.example; do
    if [ -f "${PROJECT_ROOT}/${et}" ]; then
        ok "${et} present"
    else
        fail "${et} missing"
    fi
done

# Verify production template has fail-closed markers
if grep -q 'ENVIRONMENT=prod' "${PROJECT_ROOT}/.env.production.template" 2>/dev/null; then
    ok ".env.production.template: ENVIRONMENT=prod (fail-closed Literal)"
else
    fail ".env.production.template: ENVIRONMENT=prod missing"
fi

if grep -q 'CHANGE_ME' "${PROJECT_ROOT}/.env.production.template" 2>/dev/null; then
    ok ".env.production.template: placeholder secrets marked CHANGE_ME"
else
    warn ".env.production.template: no CHANGE_ME placeholders — secrets may be real (do not commit!)"
fi

# ---------------------------------------------------------------------------
# 7. GitHub workflows (deploy job structure)
# ---------------------------------------------------------------------------
section "7. CI/CD workflow structure"

CI_FILE="${PROJECT_ROOT}/.github/workflows/ci.yml"
if [ -f "${CI_FILE}" ]; then
    ok "ci.yml present"
    if grep -q 'environment: staging' "${CI_FILE}" 2>/dev/null; then
        ok "ci.yml: staging deploy environment declared"
    else
        fail "ci.yml: staging deploy environment missing"
    fi
    if grep -q 'environment: production' "${CI_FILE}" 2>/dev/null; then
        ok "ci.yml: production deploy environment declared"
    else
        fail "ci.yml: production deploy environment missing"
    fi
    if grep -q 'can_deploy_staging' "${CI_FILE}" 2>/dev/null; then
        ok "ci.yml: can_deploy_staging output declared"
    else
        fail "ci.yml: can_deploy_staging output missing"
    fi
    if grep -q 'can_deploy_production' "${CI_FILE}" 2>/dev/null; then
        ok "ci.yml: can_deploy_production output declared"
    else
        fail "ci.yml: can_deploy_production output missing"
    fi
else
    fail "ci.yml missing"
fi

# ---------------------------------------------------------------------------
# 8. Runbook
# ---------------------------------------------------------------------------
section "8. Runbook"

if [ -f "${PROJECT_ROOT}/production_runbook.md" ]; then
    ok "production_runbook.md present"
else
    fail "production_runbook.md missing"
fi

# ---------------------------------------------------------------------------
# 9. Summary
# ---------------------------------------------------------------------------
section "Summary"

echo ""
echo "  PASS: ${PASS}  FAIL: ${FAIL}  WARN: ${WARN}"
echo ""

if [ "${FAIL}" -gt 0 ]; then
    echo -e "\033[0;31mPREFLIGHT: NOT READY — ${FAIL} failure(s) must be fixed before deploy.\033[0m"
    exit 1
elif [ "${WARN}" -gt 0 ]; then
    echo -e "\033[1;33mPREFLIGHT: READY WITH WARNINGS — ${WARN} warning(s) to review.\033[0m"
    exit 0
else
    echo -e "\033[0;32mPREFLIGHT: ALL CHECKS PASSED — ready for phase 7 provisioning.\033[0m"
    echo "    Next: owner provides staging/production hosts, SSH users, and domains."
    exit 0
fi