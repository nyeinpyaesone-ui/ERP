#!/usr/bin/env bash
# ERP SOLUTION — idempotent devcontainer postCreateCommand.
# Wires the pre-installed /opt dependencies into the workspace and generates
# matching root/backend .env files for local dev. Never overwrites existing .env.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OPT_ROOT="${ERP_OPT_ROOT:-/opt}"
cd "$REPO_ROOT"

# Link the baked venv/node_modules into their conventional repo locations so
# Makefile, pytest, and npm commands work unchanged (and survive git clean).
link_if_absent() {
  local target="$1" link="$2"
  if [ -e "$link" ] || [ -L "$link" ]; then
    return 0
  fi
  mkdir -p "$(dirname "$link")"
  ln -s "$target" "$link"
}
link_if_absent "$OPT_ROOT/erp-venv" backend/venv
link_if_absent "$OPT_ROOT/erp-deps/frontend/node_modules" backend/frontend-react/node_modules

# main.py creates ./static relative to CWD; keep it present for fresh checkouts.
mkdir -p backend/static backend/uploads

# Generate matching root .env and backend/.env from the example (same SECRET_KEY
# in both — see AGENTS.md "Two .env files must agree"), only when absent.
if [ ! -f .env ] || [ ! -f backend/.env ]; then
  python3 - <<'PY'
import os
import re
import secrets
from pathlib import Path

root = Path.cwd()
example = (root / ".env.example").read_text()
secret = secrets.token_urlsafe(48)
dev_db = "postgresql://erp_user:erp_dev_password@localhost:5432/erp_db"
env = re.sub(r"^SECRET_KEY=.*$", f"SECRET_KEY={secret}", example, flags=re.M)
env = re.sub(r"^POSTGRES_PASSWORD=.*$", "POSTGRES_PASSWORD=erp_dev_password", env, flags=re.M)
env = re.sub(r"^DATABASE_URL=.*$", f"DATABASE_URL={dev_db}", env, flags=re.M)
env = re.sub(r"^ENVIRONMENT=.*$", "ENVIRONMENT=dev", env, flags=re.M)

for target in (root / ".env", root / "backend" / ".env"):
    if not target.exists():
        target.write_text(env)
        os.chmod(target, 0o600)
PY
fi

echo "ERP dev workspace ready: python=$(python --version), node=$(node --version), npm=$(npm --version)"
echo "Run tests with: make test"
