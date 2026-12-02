#!/usr/bin/env bash
set -Eeuo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

echo "==> Preparing backend virtual environment"
python3 -m venv backend/.venv
# shellcheck disable=SC1091
source backend/.venv/bin/activate
python -m pip install --upgrade pip
python -m pip install -r backend/requirements-dev.txt

echo "==> Installing locked frontend dependencies"
cd backend/frontend-react
npm ci

echo "==> Codespaces setup completed"
echo "Backend:  source backend/.venv/bin/activate && uvicorn app.main:app --reload --host 0.0.0.0 --port 8000"
echo "Frontend: cd backend/frontend-react && npm run dev -- --host 0.0.0.0"
