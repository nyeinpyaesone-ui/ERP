# syntax=docker/dockerfile:1
###############################################################################
# ERP SOLUTION — backend image
#
# Builder and runtime deliberately share the same Debian-based Python image:
# compiled wheels and the Python ABI remain compatible, and apt/useradd are
# available in both stages. python:3.11-slim supports linux/amd64 and arm64.
###############################################################################

ARG PYTHON_IMAGE=python:3.11-slim

FROM ${PYTHON_IMAGE} AS builder

WORKDIR /app

RUN apt-get update && apt-get install -y --no-install-recommends \
    gcc \
    libc6-dev \
    libpq-dev \
    && rm -rf /var/lib/apt/lists/*

COPY requirements.txt .
RUN pip install --no-cache-dir --prefix=/install -r requirements.txt

FROM ${PYTHON_IMAGE} AS runtime

WORKDIR /app

RUN apt-get update && apt-get install -y --no-install-recommends \
    libpq5 \
    postgresql-client \
    redis-tools \
    curl \
    wget \
    ca-certificates \
    && rm -rf /var/lib/apt/lists/* \
    && groupadd --system app \
    && useradd --system --gid app --create-home --home-dir /home/app --shell /usr/sbin/nologin app

COPY --from=builder /install /usr/local
COPY --chown=app:app . .

RUN chmod +x /app/entrypoint.sh \
    && mkdir -p /app/uploads /app/static \
    && chown -R app:app /app/uploads /app/static

ENV PYTHONPATH=/app \
    PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1

USER app

EXPOSE 8000

ENTRYPOINT ["/app/entrypoint.sh"]
CMD ["uvicorn", "app.main:app", "--host", "0.0.0.0", "--port", "8000"]
