# syntax=docker/dockerfile:1
###############################################################################
# ERP SOLUTION — pre-installed ARC runner image
#
# Based on ARC's runner image and bakes the exact toolchain the ERP workflows
# need (Python 3.11 + requirements-dev, Node 24 + lockfile deps, gh CLI, jq,
# Postgres/Redis clients, Playwright Chromium) so jobs start coding/testing
# immediately instead of installing on every ephemeral pod.
#
# Build/push with buildx (no local Docker required on the agent host):
#   docker buildx build --platform linux/amd64,linux/arm64 \
#     -f infra/arc/runner-image/Dockerfile \
#     -t ghcr.io/nyeinpyaesone-ui/erp-arc-runner:latest --push .
# Then pin `template.spec.containers[?(@.name=="runner")].image` in
# infra/arc/values-erp.yaml to the published @sha256 digest.
###############################################################################

# Pinned from :latest on 2026-12-26 (amd64 + arm64 OCI index)
FROM ghcr.io/actions/actions-runner@sha256:c42d2486c3e48af611257202bf1616cceaa916d5b56d5a1c84a5a138d206e84f

USER root

ENV DEBIAN_FRONTEND=noninteractive \
    VIRTUAL_ENV=/opt/erp-venv \
    PATH=/opt/erp-venv/bin:/opt/node24/bin:${PATH} \
    PLAYWRIGHT_BROWSERS_PATH=/opt/ms-playwright \
    NODE_VERSION=v24.21.0

# System packages: Python 3.11 (CI/runtime parity), gh CLI, caches/client tools.
RUN apt-get update && apt-get install -y --no-install-recommends \
    software-properties-common \
    ca-certificates curl gnupg jq git make \
    build-essential libpq-dev postgresql-client redis-tools \
    uidmap fuse-overlayfs \
    && add-apt-repository -y ppa:deadsnakes/ppa \
    && apt-get update \
    && apt-get install -y --no-install-recommends \
    python3.11 python3.11-venv python3.11-dev \
    && curl -fsSL https://cli.github.com/packages/githubcli-archive-keyring.gpg \
      | gpg --dearmor -o /usr/share/keyrings/githubcli-archive-keyring.gpg \
    && echo "deb [arch=$(dpkg --print-architecture) signed-by=/usr/share/keyrings/githubcli-archive-keyring.gpg] https://cli.github.com/packages stable main" \
      > /etc/apt/sources.list.d/github-cli.list \
    && apt-get update && apt-get install -y --no-install-recommends gh \
    && rm -rf /var/lib/apt/lists/*

# Node 24 from the official tarball (matches .github/workflows/ci.yml setup-node '24').
RUN ARCH="$(dpkg --print-architecture)" \
    && case "$ARCH" in amd64) NODE_ARCH=x64 ;; arm64) NODE_ARCH=arm64 ;; *) echo "unsupported arch: $ARCH"; exit 1 ;; esac \
    && curl -fsSL "https://nodejs.org/dist/${NODE_VERSION}/node-${NODE_VERSION}-linux-${NODE_ARCH}.tar.xz" \
      | tar -xJ -C /opt --transform="s|node-${NODE_VERSION}-linux-${NODE_ARCH}|node24|" \
    && /opt/node24/bin/node --version && /opt/node24/bin/npm --version

# Bake backend venv from requirements-dev.txt.
COPY backend/requirements.txt backend/requirements-dev.txt /opt/erp-deps/backend/
RUN python3.11 -m venv /opt/erp-venv \
    && /opt/erp-venv/bin/pip install --no-cache-dir --upgrade pip \
    && /opt/erp-venv/bin/pip install --no-cache-dir -r /opt/erp-deps/backend/requirements-dev.txt

# Bake frontend deps from the committed lockfile.
COPY backend/frontend-react/package.json backend/frontend-react/package-lock.json /opt/erp-deps/frontend/
RUN cd /opt/erp-deps/frontend \
    && npm ci --no-audit --no-fund \
    && npm cache clean --force \
    && chmod -R a+rX /opt/erp-deps/frontend/node_modules

# Playwright Chromium OS libraries + browser binary (browser-qa job installs
# playwright@1.66.1 at runtime; baking its deps avoids `sudo apt` inside the
# hardened runner container where allowPrivilegeEscalation=false).
RUN cd /opt/erp-deps/frontend \
    && npm install --no-save --no-package-lock playwright@1.66.1 \
    && npx playwright install-deps chromium \
    && mkdir -p /opt/ms-playwright \
    && npx playwright install chromium \
    && rm -rf /root/.cache/ms-playwright \
    && chmod -R a+rX /opt/ms-playwright

# Login shells reset PATH from /etc/profile; persist venv + node paths there.
RUN printf 'export PATH="/opt/erp-venv/bin:/opt/node24/bin:$PATH"\n' > /etc/profile.d/erp-toolchain.sh \
    && chmod 644 /etc/profile.d/erp-toolchain.sh

USER runner

RUN bash -lc 'python --version && pytest --version && ruff --version && black --version \
    && node --version && npm --version && gh --version && jq --version \
    && psql --version && redis-cli --version'
