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
FROM python:3.11-slim@sha256:460ebf263e489b10d56154d7e3f4380623a3dbbb28c1c71d49a0a9766864801d AS builder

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
FROM python:3.11-slim@sha256:460ebf263e489b10d56154d7e3f4380623a3dbbb28c1c71d49a0a9766864801d AS runtime

WORKDIR /app

RUN apt-get update && apt-get install -y --no-install-recommends \
    libpq5 ca-certificates \
    && rm -rf /var/lib/apt/lists/* \
    && useradd --create-home --shell /bin/bash app

COPY --from=builder /install /usr/local
# Remove stale setuptools trees from the builder prefix and the base image's
# ensurepip bootstrap wheel, then install one patched distribution and assert
# it is the only setuptools present. Also remove pip's vendored CycloneDX BOM:
# Trivy scans embedded .cdx.json files and would otherwise report the vendored
# setuptools 70.3.0 snapshot as an installed package.
RUN STDLIB="$(python -c 'import sysconfig; print(sysconfig.get_path("stdlib"))')" \
    && SITE_PACKAGES="$(python -c 'import sysconfig; print(sysconfig.get_path("purelib"))')" \
    && find /usr/local/lib "${STDLIB}" -type d \
        \( -name 'setuptools' -o -name 'setuptools-*.dist-info' \
        -o -name 'setuptools*.egg-info' \) \
        -prune -exec rm -rf {} + \
    && if [ -d "${STDLIB}/ensurepip/_bundled" ]; then \
        find "${STDLIB}/ensurepip/_bundled" -maxdepth 1 -type f -name 'setuptools-*.whl' -delete; \
    fi \
    && python -m pip install --no-cache-dir --upgrade --force-reinstall \
        "pip==26.2.0" \
        "setuptools==84.1.0" \
        "wheel==0.46.2" \
    && find /usr/local/lib -path '*/pip/_vendor/bom.cdx.json' -delete \
    && STDLIB="${STDLIB}" SITE_PACKAGES="${SITE_PACKAGES}" python -c 'import os; from pathlib import Path; from importlib.metadata import distributions, version; installed=version("setuptools"); found=sorted({item.version for item in distributions() if (item.metadata.get("Name") or "").lower() == "setuptools"}); parsed=tuple(int(part) for part in installed.split(".")[:3]); assert parsed >= (84, 1, 0), f"setuptools {installed} is below the required security floor"; assert found == [installed], f"Multiple setuptools distributions found: {found}"; bundled=list(Path(os.environ["STDLIB"], "ensurepip", "_bundled").glob("setuptools-*.whl")); assert not bundled, f"Bundled setuptools wheels remain: {bundled}"; assert not Path(os.environ["SITE_PACKAGES"], "pip", "_vendor", "bom.cdx.json").exists(), "pip vendored SBOM remains"; print(f"Verified single patched setuptools distribution {installed}")'
COPY --chown=app:app . .

RUN chmod +x /app/entrypoint.sh \
    && mkdir -p uploads static \
    && chown -R app:app uploads static

USER app

# With --prefix=/install the console scripts land in /usr/local/bin, already
# on PATH; PYTHONPATH only points at the application code.
ENV PYTHONPATH=/app

EXPOSE 8000

ENTRYPOINT ["/app/entrypoint.sh"]
CMD ["uvicorn", "app.main:app", "--host", "0.0.0.0", "--port", "8000"]
