# syntax=docker/dockerfile:1
###############################################################################
# ERP SOLUTION — reusable development workspace image
#
# Pre-installs the entire ERP toolchain (Node 24 + Python 3.11 venv + backend
# requirements-dev + frontend lockfile deps + Postgres/Redis clients + gh CLI
# via devcontainer feature) so VS Code Dev Containers and GitHub Codespaces
# boot into a ready-to-code workspace without a first-run install.
#
# Built and published by .github/workflows/dev-workspace.yml; base image and
# features are tracked by Dependabot's devcontainers ecosystem.
###############################################################################
FROM mcr.microsoft.com/devcontainers/javascript-node:24-bookworm

ENV DEBIAN_FRONTEND=noninteractive \
    VIRTUAL_ENV=/opt/erp-venv \
    PATH=/opt/erp-venv/bin:${PATH} \
    ENVIRONMENT=dev

# Debian bookworm's default python3 is 3.11 — the same interpreter CI and the
# backend runtime image use. libpq-dev is required by psycopg2-binary builds.
RUN apt-get update && apt-get install -y --no-install-recommends \
    python3.11 \
    python3.11-venv \
    python3.11-dev \
    build-essential \
    libpq-dev \
    postgresql-client \
    redis-tools \
    make \
    jq \
    ca-certificates \
    && rm -rf /var/lib/apt/lists/*

# Bake backend dependencies into an isolated venv. postCreateCommand symlinks
# it to backend/venv so `make test`, `make lint` and the documented
# `. venv/bin/activate` workflow work unchanged.
COPY backend/requirements.txt backend/requirements-dev.txt /opt/erp-deps/backend/
RUN python3.11 -m venv /opt/erp-venv \
    && /opt/erp-venv/bin/pip install --no-cache-dir --upgrade pip \
    && /opt/erp-venv/bin/pip install --no-cache-dir -r /opt/erp-deps/backend/requirements-dev.txt

# Bake frontend dependencies from the committed lockfile (npm ci -> no drift).
# postCreateCommand symlinks this to backend/frontend-react/node_modules.
COPY backend/frontend-react/package.json backend/frontend-react/package-lock.json /opt/erp-deps/frontend/
RUN cd /opt/erp-deps/frontend \
    && npm ci --no-audit --no-fund \
    && npm cache clean --force

# postCreateCommand runs as the `node` user; allow writes to the symlinked venv
# and node_modules (e.g. when adding a package inside the workspace).
RUN chown -R node:node /opt/erp-venv /opt/erp-deps

# Login shells (`bash -lc`, VS Code terminals) reset PATH from /etc/profile;
# persist the venv PATH there so `python`, `pytest`, `ruff`, `black` work in any shell.
RUN printf 'export PATH="/opt/erp-venv/bin:$PATH"\n' > /etc/profile.d/erp-venv.sh \
    && chmod 644 /etc/profile.d/erp-venv.sh

# Verify the pre-installed toolchain at image build time; a broken base image
# or dependency resolution must fail the build, not the developer's first run.
RUN bash -lc 'python --version && pytest --version && ruff --version && black --version \
    && node --version && npm --version && psql --version && redis-cli --version'
