# syntax=docker/dockerfile:1
###############################################################################
# ERP SOLUTION — frontend image (static Vite build served by nginx)
#
# Multi-arch: node:24-alpine and nginx:alpine are manifest lists covering
# linux/amd64 and linux/arm64, so this image builds natively on both. The
# produced bundle is architecture-neutral JS/CSS; only the nginx runtime
# differs per platform, which the manifest list resolves at pull time.
###############################################################################
FROM node:24-alpine@sha256:deb5d6677935319519001805859a80efb24b45a7e9e291f574809f3b938eba6f AS builder

WORKDIR /app
# Copy the lockfile alongside the manifest so `npm ci` installs exactly the
# versions CI resolves. The previous `COPY package.json .` + `npm install`
# resolved fresh from the registry, so image contents could drift from the
# lockfile that backend/frontend-react/package-lock.json pins.
COPY package.json package-lock.json ./
RUN npm ci
COPY . .
RUN npm run build

FROM nginx:alpine@sha256:25a0ee122bb000ec1286aa01f6dd34c8e01fb1a2c730e723398c513093cdc2c8
# Upgrade busybox to the fixed release (1.37.0-r35) to clear the fixable HIGH
# busybox/ssl_client CVEs flagged by Trivy on the alpine 3.24.4 base image.
RUN apk upgrade --no-cache busybox
COPY --from=builder /app/dist /usr/share/nginx/html
COPY nginx.conf /etc/nginx/conf.d/default.conf
EXPOSE 80

