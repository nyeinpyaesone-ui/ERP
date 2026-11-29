#!/usr/bin/env bash
###############################################################################
# ERP SOLUTION — Local development bootstrap
# Installs backend/frontend dependencies and creates local environment files.
# It does not start services or install the unverified
# mobile app. Run from any directory.
###############################################################################

set -Eeuo pipefail

ROOT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

info() { printf '\033[0;36m[i]\033[0m %s\n' "$1"; }
ok()   { printf '\033[0;32m[✓]\033[0m %s\n' "$1"; }
warn() { printf '\033[1;33m[!]\033[0m %s\n' "$1"; }
die()  { printf '\033[0;31m[✗]\033[0m %s\n' "$1" >&2; exit 1; }

for cmd in python3 node npm; do
  command -v "$cmd" >/dev/null 2>&1 || die "Required command not found: $cmd"
done

python_version="$(python3 -c 'import sys; print(f"{sys.version_info.major}.{sys.version_info.minor}")')"
python3 -c 'import sys; raise SystemExit(0 if sys.version_info >= (3, 11) else 1)' ||
  die "Python 3.11+ is required (found $python_version)."
node_major="$(node -p 'Number(process.versions.node.split(".")[0])')"
[ "$node_major" -ge 20 ] || die "Node.js 20+ is required (found $(node --version))."

[ -f ".env.example" ] || die "Missing repository template: .env.example"
[ -f "backend/requirements-dev.txt" ] || die "Missing backend/requirements-dev.txt"
[ -f "backend/frontend-react/package-lock.json" ] || die "Missing frontend package-lock.json"

info "Preparing local environment files..."
python3 - <<'PY'
from pathlib import Path
import secrets
from urllib.parse import quote_plus, urlsplit, urlunsplit

root = Path.cwd()
template = root / ".env.example"
root_env = root / ".env"
backend_env = root / "backend" / ".env"

def parse_env(path):
    values = {}
    if path.exists():
        for line in path.read_text(encoding="utf-8").splitlines():
            stripped = line.strip()
            if not stripped or stripped.startswith("#") or "=" not in stripped:
                continue
            key, value = stripped.split("=", 1)
            values[key.strip()] = value.strip().strip('"').strip("'")
    return values

def render_env(source, destination, values):
    lines = source.read_text(encoding="utf-8").splitlines()
    seen = set()
    output = []
    for line in lines:
        stripped = line.strip()
        if stripped and not stripped.startswith("#") and "=" in line:
            key = line.split("=", 1)[0].strip()
            if key in values:
                output.append(f"{key}={values[key]}")
                seen.add(key)
                continue
        output.append(line)
    for key, value in values.items():
        if key not in seen:
            output.append(f"{key}={value}")
    destination.write_text("\n".join(output) + "\n", encoding="utf-8")
    destination.chmod(0o600)

root_values = parse_env(root_env) if root_env.exists() else parse_env(template)
defaults = {
    "ENVIRONMENT": "dev",
    "POSTGRES_USER": "erp_user",
    "POSTGRES_DB": "erp_db",
}
for key, value in defaults.items():
    if not root_values.get(key) or root_values[key].startswith("CHANGE_ME"):
        root_values[key] = value

password = root_values.get("POSTGRES_PASSWORD", "")
if not password or password.startswith("CHANGE_ME"):
    password = secrets.token_hex(24)
    root_values["POSTGRES_PASSWORD"] = password

secret = root_values.get("SECRET_KEY", "")
if not secret or secret.startswith("CHANGE_ME"):
    secret = secrets.token_hex(32)
    root_values["SECRET_KEY"] = secret

user = root_values["POSTGRES_USER"]
database = root_values["POSTGRES_DB"]
if not root_env.exists():
    root_values["DATABASE_URL"] = (
        f"postgresql://{quote_plus(user)}:{quote_plus(password)}@postgres:5432/{quote_plus(database)}"
    )
    root_values["REDIS_URL"] = "redis://redis:6379/0"
else:
    # A root Compose environment must address services by their Compose names.
    db_url = root_values.get("DATABASE_URL", "")
    if db_url:
        parts = urlsplit(db_url)
        if parts.hostname in {"localhost", "127.0.0.1"}:
            host = "postgres"
            netloc = parts.netloc.rsplit("@", 1)[-1]
            auth = parts.netloc.rsplit("@", 1)[0] + "@" if "@" in parts.netloc else ""
            port = f":{parts.port}" if parts.port else ""
            root_values["DATABASE_URL"] = urlunsplit(
                (parts.scheme, f"{auth}{host}{port}", parts.path, parts.query, parts.fragment)
            )
    redis_url = root_values.get("REDIS_URL", "")
    if redis_url:
        parts = urlsplit(redis_url)
        if parts.hostname in {"localhost", "127.0.0.1"}:
            auth = parts.netloc.rsplit("@", 1)[0] + "@" if "@" in parts.netloc else ""
            port = f":{parts.port}" if parts.port else ""
            root_values["REDIS_URL"] = urlunsplit(
                (parts.scheme, f"{auth}redis{port}", parts.path, parts.query, parts.fragment)
            )

if not root_env.exists():
    render_env(template, root_env, root_values)
    print("Created .env (Docker Compose service addresses).")
else:
    # Preserve configured values, but replace known template placeholders and
    # correct localhost URLs that cannot resolve from inside Compose containers.
    render_env(root_env, root_env, root_values)
    print("Preserved configured .env values and filled missing/template settings.")

if not backend_env.exists():
    backend_values = dict(root_values)
    db_url = backend_values.get("DATABASE_URL", "")
    if db_url:
        parts = urlsplit(db_url)
        if parts.hostname == "postgres":
            auth = parts.netloc.rsplit("@", 1)[0] + "@" if "@" in parts.netloc else ""
            port = f":{parts.port}" if parts.port else ""
            backend_values["DATABASE_URL"] = urlunsplit(
                (parts.scheme, f"{auth}localhost{port}", parts.path, parts.query, parts.fragment)
            )
    redis_url = backend_values.get("REDIS_URL", "")
    if redis_url:
        parts = urlsplit(redis_url)
        if parts.hostname == "redis":
            auth = parts.netloc.rsplit("@", 1)[0] + "@" if "@" in parts.netloc else ""
            port = f":{parts.port}" if parts.port else ""
            backend_values["REDIS_URL"] = urlunsplit(
                (parts.scheme, f"{auth}localhost{port}", parts.path, parts.query, parts.fragment)
            )
    backend_values["ENVIRONMENT"] = "dev"
    render_env(template, backend_env, backend_values)
    print("Created backend/.env (localhost addresses for the local API process).")
else:
    backend_values = parse_env(backend_env)
    for key, value in root_values.items():
        current = backend_values.get(key, "")
        if not current or current.startswith("CHANGE_ME"):
            backend_values[key] = value

    # Local API processes use localhost, not Compose's internal DNS names.
    backend_db_url = backend_values.get("DATABASE_URL", "")
    if not backend_db_url or "CHANGE_ME" in backend_db_url or urlsplit(backend_db_url).hostname == "postgres":
        compose_parts = urlsplit(root_values.get("DATABASE_URL", ""))
        if compose_parts.hostname == "postgres":
            auth = compose_parts.netloc.rsplit("@", 1)[0] + "@" if "@" in compose_parts.netloc else ""
            port = f":{compose_parts.port}" if compose_parts.port else ""
            backend_values["DATABASE_URL"] = urlunsplit(
                (compose_parts.scheme, f"{auth}localhost{port}", compose_parts.path, compose_parts.query, compose_parts.fragment)
            )
    backend_redis_url = backend_values.get("REDIS_URL", "")
    if not backend_redis_url or "CHANGE_ME" in backend_redis_url or urlsplit(backend_redis_url).hostname == "redis":
        compose_parts = urlsplit(root_values.get("REDIS_URL", ""))
        if compose_parts.hostname == "redis":
            auth = compose_parts.netloc.rsplit("@", 1)[0] + "@" if "@" in compose_parts.netloc else ""
            port = f":{compose_parts.port}" if compose_parts.port else ""
            backend_values["REDIS_URL"] = urlunsplit(
                (compose_parts.scheme, f"{auth}localhost{port}", compose_parts.path, compose_parts.query, compose_parts.fragment)
            )
    if backend_values.get("ENVIRONMENT") not in {"dev", "test", "prod"}:
        backend_values["ENVIRONMENT"] = "dev"
    render_env(backend_env, backend_env, backend_values)
    print("Preserved configured backend/.env values and filled missing/template settings.")

root_secret = parse_env(root_env).get("SECRET_KEY")
backend_secret = parse_env(backend_env).get("SECRET_KEY")
if root_secret != backend_secret:
    print("WARNING: SECRET_KEY differs between .env and backend/.env; align them before using both environments.")
PY

info "Installing backend development dependencies..."
if [ ! -d "backend/venv" ]; then
  python3 -m venv backend/venv
  ok "Created backend/venv"
fi
backend/venv/bin/python -m pip install -r backend/requirements-dev.txt
ok "Backend dependencies installed"

info "Installing frontend dependencies..."
(
  cd backend/frontend-react
  npm ci
)
ok "Frontend dependencies installed"

echo
echo "=========================================="
echo "  ERP SOLUTION bootstrap complete"
echo "=========================================="
echo
echo "Next steps (Docker-capable host):"
echo "  1. docker compose up -d postgres redis"
echo "  2. cd backend && . venv/bin/activate && uvicorn app.main:app --reload"
echo "  3. In another terminal: cd backend/frontend-react && npm run dev"
echo
echo "Frontend: http://localhost:3000"
echo "API docs: http://localhost:8000/docs"
echo "Tests:    make test"
echo
echo "If Docker is unavailable (for example, Termux/proot-distro), use native"
echo "PostgreSQL/Redis and see docs/END_USER_INSTALL.md#termux--proot-distro-android-arm64."
