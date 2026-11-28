# Development-only image for GitHub Codespaces.
# Keep this separate from backend/Dockerfile, which builds the production API.
FROM mcr.microsoft.com/devcontainers/python:1-3.11-bookworm

RUN apt-get update \
    && apt-get install -y --no-install-recommends \
        build-essential \
        libpq-dev \
        postgresql-client \
        redis-tools \
    && rm -rf /var/lib/apt/lists/*
