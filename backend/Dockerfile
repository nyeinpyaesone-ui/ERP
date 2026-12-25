# syntax=docker/dockerfile:1
###############################################################################
# ERP SOLUTION — backend image
#
# Multi-arch: python:3.11-slim is a manifest list covering linux/amd64 and
# linux/arm64 (and ppc64le/s390x), so this Dockerfile builds natively on both
# without any architecture-specific layer. Build for several platforms with:
#   docker buildx build --platform linux/amd64,linux/arm64 --push ...
# or locally via ./docker-build.sh --platform=linux/amd64,linux/arm64 --push
#
# Builder note: `pip install --prefix=/install` (not --user) is used because
# the --user site lives under /root/.local in the builder; copying it into a
# non-root home made the interpreter skip it unless PYTHONNOUSERSITE happened
# to be unset. The prefix has no such dependency.
###############################################################################

# Build stage
FROM python:3.11-slim AS builder

WORKDIR /app

RUN apt-get update && apt-get install -y --no-install-recommends \
    gcc \
    libc6-dev \
    libpq-dev \
    && rm -rf /var/lib/apt/lists/*

# Pip's wheel cache resolves manylinux wheels per-interpreter; installing into
# an isolated prefix keeps the runtime stage free of build tooling.
COPY requirements.txt .
RUN pip install --no-cache-dir --prefix=/install -r requirements.txt

# Runtime stage: keep compilers and development headers out of production.
FROM python:3.11-slim AS runtime

WORKDIR /app

RUN apt-get update && apt-get install -y --no-install-recommends \
    libpq5 postgresql-client redis-tools curl wget ca-certificates \
    && rm -rf /var/lib/apt/lists/* \
    && useradd --create-home --shell /bin/bash app

COPY --from=builder /install /usr/local
RUN echo 'DIAG_BEFORE_CLEANUP' && find /usr/local /usr/lib -iname '*setuptools*' 2>/dev/null | grep -E '70\.3\.0|ensurepip' | head -40 || true
# Remove stale setuptools trees from the builder prefix and the base image's
# ensurepip bootstrap wheel (Python 3.11 bundles setuptools 70.3.0 there, which
# scanners report even after upgrading site-packages). Reinstall one patched
# distribution and assert it is the only one present before shipping.
RUN find /usr/local /usr/lib -type d \
        \( -name 'setuptools' -o -name 'setuptools-*.dist-info' \
        -o -name 'setuptools*.egg-info' \) \
        -prune -exec rm -rf {} + \
    && if [ -d /usr/local/lib/python3.11/ensurepip/_bundled ]; then \
        find /usr/local/lib/python3.11/ensurepip/_bundled -maxdepth 1 -type f -name 'setuptools-*.whl' -delete; \
    fi \
    && python -m pip install --no-cache-dir --upgrade --force-reinstall \
        "pip>=26.2.0" \
        "setuptools>=84.1.0" \
        "wheel>=0.46.2" \
    && echo 'DIAG_AFTER_CLEANUP' \
    && (find /usr/local /usr/lib -iname '*setuptools*' 2>/dev/null | grep -E '70\.3\.0|ensurepip' | head -40 || true) \
    && python -c 'from pathlib import Path; from importlib.metadata import distributions, version; installed=version("setuptools"); found=sorted({item.version for item in distributions() if (item.metadata.get("Name") or "").lower() == "setuptools"}); parsed=tuple(int(part) for part in installed.split(".")[:3]); assert parsed >= (84, 1, 0), f"setuptools {installed} is below the required security floor"; assert found == [installed], f"Multiple setuptools distributions found: {found}"; bundled=list(Path("/usr/local/lib/python3.11/ensurepip/_bundled").glob("setuptools-*.whl")); assert not bundled, f"Bundled setuptools wheels remain: {bundled}"; print(f"Verified single patched setuptools distribution {installed}")'
COPY --chown=app:app . .

RUN chmod +x /app/entrypoint.sh \
    && mkdir -p uploads static \
    && chown -R app:app uploads static

RUN echo 'DIAG_ALL_SETUPTOOLS' \
    && (find / -path /proc -prune -o -path /sys -prune -o -path /dev -prune \
        -iname '*setuptools*' -print 2>/dev/null | head -80 || true) \
    && echo 'DIAG_FILES_70_3_0' \
    && (find / -path /proc -prune -o -path /sys -prune -o -path /dev -prune \
        -type f \( -name METADATA -o -name PKG-INFO \) \
        -exec grep -l '70\.3\.0' {} + 2>/dev/null | head -40 || true) \
    && echo 'DIAG_GREP_70_3_0' \
    && (grep -RIl '70\.3\.0' /usr /opt /root /tmp /var /app 2>/dev/null | head -40 || true)

USER app

# With --prefix=/install the console scripts land in /usr/local/bin, already
# on PATH; PYTHONPATH only points at the application code.
ENV PYTHONPATH=/app

EXPOSE 8000

ENTRYPOINT ["/app/entrypoint.sh"]
CMD ["uvicorn", "app.main:app", "--host", "0.0.0.0", "--port", "8000"]
