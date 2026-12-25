# DevOps audit — ERP SOLUTION (phase 4 QA expert panel)

Scope: `.ship/context/5750ab6f9a0a/4-qa.yml` changed files (`backend/Dockerfile`,
`backend/frontend-react/Dockerfile`, `.github/dependabot.yml`, `.github/workflows/ci.yml`,
`README.md`, `progress.md`, the 6 test files, `vitest.config.ts`) plus the minimal ops
surface those files lock down: `docker-compose.prod.yml`, `nginx.conf`, `nginx/*.conf`,
`scripts/{lib,deploy-blue-green,backup,setup-ssl,configure-github-actions,notify}.sh`,
`install.sh`, `.env*.template`, `docs/{BLUE_GREEN_DEPLOYMENT,BACKUP_RESTORE}.md`.
Branch `opencode/workspace` vs `origin/main`. Nothing was executed locally (host policy: no
tests/linters/builds/migrations/containers); every finding is static with a concrete
`file:line` and a repro/condition. No secret values are reproduced here.

## Summary: 1 critical · 6 major · 5 minor

---

### [CRITICAL] Database backups are never taken, and the documented restore path cannot work

- Area: backup / recovery
- Gap:
  - `scripts/backup.sh:26` sets `PROJECT_NAME="${ENVIRONMENT}-blue"` and `:57` gates the
    DB dump on `docker compose -p "${PROJECT_NAME}" -f /opt/erp-solution/docker-compose.prod.yml ps postgres | grep -q "Up"`.
    But nothing in the deploy path sets a project name: `scripts/deploy-blue-green.sh:128,145,284`
    invoke compose with only `--env-file … -f /opt/erp-solution/docker-compose.prod.yml`, so
    Compose derives the project name from the compose directory → `erp-solution`, never
    `production-blue`. `compose ps` filters by project label, so it matches nothing.
  - `scripts/backup.sh:62-65` then writes `database.skipped`, prints
    `Backup Complete!` (`:95`) and **exits 0**. No DB dump is produced.
  - The only restore procedures in the runbook use the same nonexistent project name:
    `docs/BACKUP_RESTORE.md:123,127,134,165-179,185-195,201,211,227,230`
    (`docker compose -p production-blue …`), so every restore command fails with
    "no container found"/empty `exec`.
  - `scripts/backup.sh:28` hardcodes `ENV_FILE="/opt/erp-solution/.env.production"` even when
    the `staging` argument is passed (so a staging run would dump against prod credentials),
    and `:31-32` `source`s that file as shell (which `scripts/lib.sh:236-264` deliberately
    refuses to do because `.env` is data).
  - `scripts/backup.sh:46-52` tars `/opt/erp-solution` with no `.env*`/`ssl/` exclusions, so
    `source_code.tar.gz` contains `.env.production` / `.env.staging` and
    `ssl/live/*/privkey.pem` in plaintext, directly contradicting its own comment at `:67`
    ("WITHOUT copying .env.production which contains secrets"). `install.sh:174-180` never
    restricts the mode of `backups/`.
  - Nothing schedules a backup: `install.sh:593-603` installs no cron/timer; the docs only
    show a hand-written crontab/systemd snippet (with a different path, `…/ERP/scripts/backup.sh`).
  - There is no restore script and no restore test anywhere (`scripts/` has `rollback.sh`, no
    `restore.sh`; `docs/BACKUP_RESTORE.md:264-282` is a manual monthly checklist item, not a
    verified procedure).
- Consequence: the host has no recoverable DB backup while every backup run reports success.
  A disk loss, runaway migration or bad delete is unrecoverable; the restore commands in the
  runbook fail; and the tarball that does exist leaks the prod secrets and TLS private keys.
  This is the "a backup you haven't restored is a hope" failure in its worst form.
- Repro: on any deployed host run `./scripts/backup.sh` → output shows
  `! PostgreSQL not running, database backup skipped` and `Backup Complete!`, exit 0;
  `tar -tzf backups/erp_backup_production_*/source_code.tar.gz | grep '\.env\.'` lists
  `.env.production`; then run the restore block from `docs/BACKUP_RESTORE.md:165-179` → fails.
- Fix:
  1. Drop `-p "${PROJECT_NAME}"` (or derive it: `docker compose ls` / `--project-name`
     exported once by `scripts/lib.sh` and used by deploy + backup + docs), and use the same
     value in `docs/BACKUP_RESTORE.md`.
  2. Treat a missing/empty dump for a running stack as a hard failure (non-zero exit, and
     fail the cron wrapper).
  3. Select the env file from the environment argument (`erp_detect_env_file`), parse it with
     `erp_load_env` instead of `source`, exclude `.env*` and `ssl/` from the tarball, and
     `chmod 700` the backup directory.
  4. Install a systemd timer/cron in `install.sh` and add a restore drill: a
     `scripts/restore.sh` plus a scheduled CI/host job that restores the latest dump into a
     throwaway `postgres:15-alpine` container and counts rows. Record the last drill date.

---

### [MAJOR] The only image-publishing path (multi-arch) has no QEMU and will fail on the first real release

- Area: deploy / CI
- Gap: `.github/workflows/ci.yml:340-347` states "QEMU for the arm64 stage comes from
  docker/setup-buildx-action's default qemu-static installation", and `:354` / `:419` build
  `platforms: linux/amd64,linux/arm64` whenever `can_push == 'true'`. Neither image job uses
  `docker/setup-qemu-action` (the only reference in the repo is `ghcr-publish.yml:47-48`).
  `docker/setup-buildx-action` does not install QEMU/binfmt — its own docs require a
  separate `docker/setup-qemu-action` step, and the `ubuntu-24.04` runner image does not ship
  `qemu-user-static`/`binfmt`.
- Consequence: every build until now has run with `can_push=false` (single-arch local load,
  `:352-354`), so the arm64 path has never been exercised. The first run with
  `DOCKER_USER` + both `DOCKER_PAT_*` secrets set fails inside the arm64 builder
  (`RUN pip install …` / `RUN npm ci …` → exec format error / missing `qemu-aarch64`
  handler), blocking `docker-backend`/`docker-frontend` and therefore both deploy jobs.
  Release-time, not PR-time: PR and merge-group runs stay single-arch and green.
- Fix: add a SHA-pinned `docker/setup-qemu-action` step before `docker/setup-buildx-action`
  in both `docker-backend` and `docker-frontend` (same pin as `ghcr-publish.yml:48`), or
  drop `linux/arm64` until it is actually verified. Prove it with one `workflow_dispatch`
  run that publishes and then pull the manifest.

---

### [MAJOR] Production Compose never forwards the documented Settings, so payments/email/TTL config is silently ignored

- Area: environment hygiene
- Gap: `docker-compose.prod.yml:47-53` (and green `:78-84`) whitelists only `DATABASE_URL`,
  `REDIS_URL`, `SECRET_KEY`, `ENVIRONMENT`, `OLLAMA_BASE_URL`, `CORS_ORIGINS`. There is no
  `env_file:` on either backend service. `scripts/lib.sh:184-191` only passes `--env-file`
  for Compose interpolation, so any `${VAR}` not referenced in the compose file never enters
  the container. `backend/app/config.py:30-32,63-84` defines `SMTP_*`, `STRIPE_*`,
  `ALGORITHM`, `ACCESS_TOKEN_EXPIRE_MINUTES`, `REFRESH_TOKEN_EXPIRE_DAYS`,
  `OLLAMA_MODEL`, `MAX_UPLOAD_SIZE`; `.env.production.template:20-52` documents them as
  live settings and `install.sh:229-256` writes them into `/opt/erp-solution/.env.production`.
- Consequence:
  - `POST /api/v1/payments/create-intent` always returns `400 Stripe not configured`
    (`backend/app/routers/payments.py:31-32`) and `/webhook` returns `400 Webhook secret not
    configured` (`:78-79`), even after the operator fills `STRIPE_SECRET_KEY` /
    `STRIPE_WEBHOOK_SECRET`.
  - Any SMTP integration reads defaults (`SMTP_USER=""`), so mail never sends.
  - `ACCESS_TOKEN_EXPIRE_MINUTES` silently falls back to the 1440-minute default
    (`config.py:31`) instead of the 30 minutes in `.env.production.template:24` / `:14` —
    production JWTs live 24h.
- Repro: deploy with a filled `.env.production`; `docker compose --env-file .env.production
  -f docker-compose.prod.yml exec backend env | grep -E 'STRIPE|SMTP|ACCESS_TOKEN'` is empty;
  call the payments endpoint → 400.
- Fix: add `env_file:` to both backend services (parameterised per environment, e.g.
  `${ERP_APP_ENV_FILE:-.env.production}`) or explicitly list every `Settings` key in
  `environment:`. Add a CI check that every key in `.env.production.template` is either a
  `Settings` field forwarded to the container or documented as compose-only.

---

### [MAJOR] Production has no CI rollback path, and the only CI workaround rebuilds (and overwrites) the immutable tag

- Area: deploy / rollback
- Gap: `inputs.rollback` and its validation are wired only into `deploy-staging`
  (`ci.yml:26-29`, `:602-610`, `:612-628`). `deploy-production` (`:682-777`) accepts only
  `deploy_production` and only from a `v*` tag. `ci.yml:302-309,375-383` tags images with
  `type=ref,event=tag` and `type=sha`, and `:348-359,413-424` push them.
- Consequence: rolling production back to a previous release via GitHub Actions has no
  supported path. The only CI-side workaround — `gh workflow run ci.yml --ref v1.2.2 -f
  deploy_production=true` — re-runs the build jobs for that old commit and pushes
  `erp-solution-{backend,frontend}:sha-<oldsha>` (and the `v1.2.2` ref tag) again, replacing
  the exact artifact you were trying to restore to. The rebuild is not byte-identical
  (`backend/Dockerfile:56-59` unpinned `pip/setuptools/wheel`; `backend/frontend-react/Dockerfile:24`
  `apk upgrade --no-cache`), so a rollback can land a different image under the same tag.
  Rollback exists only as an SSH-and-hope host action (`scripts/deploy-blue-green.sh … --rollback`),
  which contradicts "Always keep a rollback point" and the staging-only symmetry.
- Fix: add a validated `rollback_production` input (reuse `:602-610`'s regex) to
  `deploy-production` that runs `./scripts/deploy-blue-green.sh production "$VERSION" --rollback`
  with `VERSION` from the input and never rebuilds; and make `docker-*` skip `push` (or fail
  a pre-check) when the target tag already exists in the registry, so tags are truly immutable.

---

### [MAJOR] Nothing monitors or alerts in production — no uptime probe, no error monitor, no alert that reaches a channel

- Area: monitoring / alerting
- Gap:
  - No scheduled workflow probes `/health` or `/ready` (`grep schedule:` in
    `.github/workflows/` matches only `codeql.yml:19-20`); no uptime/external monitor config
    exists anywhere in the repo.
  - `scripts/notify.sh` (Slack/Discord/Teams/email) is never called — the only references are
    its own file and `AGENTS PROFILE/TOOLS.md:79`. `deploy-blue-green.sh` returns status
    only to the invoking shell; `ci.yml:663-680`/`:778-794` update GitHub Deployment statuses
    with no notification channel and no `environment.url` that a human watches.
  - `GET /metrics` exists (`backend/app/main.py:115-120`) but nothing scrapes it: no
    Prometheus/Grafana/Alertmanager service in `docker-compose.prod.yml`, and `nginx.conf`
    intentionally does not proxy it. The Prometheus/alert rules in
    `infra/k8s/monitoring/prometheus.yaml` belong to the non-CI k8s scaffold
    (`AGENTS.md:22,82`) and have no Alertmanager/receiver.
  - Backup failure is silent by construction (`scripts/backup.sh:62-65,95` exit 0), and the
    one doc line about alerting (`docs/BACKUP_RESTORE.md:353`) is an unchecked checkbox.
- Consequence: an outage (backend down, DB unreachable, TLS expiry, nginx crash, failed
  backup) is discovered by users, not by an alert. `ready` can flip to 503 with nobody paged.
- Fix (minimal): add a `schedule:` GitHub workflow (every 5 min) that curls
  `https://${{ vars.PRODUCTION_DOMAIN }}/health` and `/ready` and on failure calls
  `scripts/notify.sh` (or posts to a `secrets.OPS_ALERT_WEBHOOK`); call `notify.sh` at the
  end of the deploy jobs (success/failure); wrap the backup timer with `|| notify.sh
  backup_failed`; optionally ship a Prometheus + Alertmanager pair scraping `backend:8000/metrics`
  with a `BackendDown`/`ReadinessFailing` rule routed to the same webhook.

---

### [MAJOR] Installer writes a TLS server block for the wrong domain before the cert exists, so nginx cannot start on first (and repeat) installs and the installer still reports success

- Area: domain / TLS / deploy repeatability
- Gap:
  - `install.sh:596` calls `prepare_nginx_config "${DOMAIN}"` (the **base** domain) which at
    `:284` calls `erp_render_ssl_conf "${domain}"` → `scripts/lib.sh:588-608` emits
    `server_name erp.example.com;` with `ssl_certificate /etc/nginx/ssl/live/erp.example.com/fullchain.pem`.
  - The certificate is actually issued later (`install.sh:601` `obtain_ssl`, `:381,418-425`)
    for `-d api.${domain} -d app.${domain}` and stored under `ssl/live/api.${domain}/`
    (`:421-424`), i.e. a path the just-written `ssl.conf` does not reference.
  - `start_application` (`:368-373`, called at `:600`, **before** `obtain_ssl`) starts
    `erp-nginx` with that config, so on a fresh host nginx exits with
    `cannot load certificate "/etc/nginx/ssl/live/<base>/fullchain.pem"` (and on a re-run of
    `install.sh` on a live host it overwrites the working `api.<domain>` config and
    crash-loops the running proxy).
  - Recovery depends on an undocumented side effect: `verify_deployment` (`:468-471`)
    re-renders `ssl.conf` for `api.${domain}` and calls `erp_reload_nginx … || true`, which
    only takes effect if Docker's restart backoff happens to relaunch the crash-looping
    container; if it does not, `verify_deployment` merely warns (`:489-494`) and the script
    ends with `installation complete` (`:605-608`, exit 0), advertising
    `https://app.${domain}` (`:506,518`) while the proxy is down.
  - Even on the happy path, `app.${domain}` has no TLS server block of its own; port 80
    falls through to the `default_server` (`nginx.conf:56-61`), which serves the app over
    plain HTTP with no `http→https` or `www→apex` redirect for that hostname.
- Consequence: the headline "one-command production install" path (`README.md:46-52`,
  `docs/END_USER_INSTALL.md`) leaves the stack unreachable or flapping, and re-running the
  installer on a healthy host causes a proxy outage. There is no `www` canonicalisation and
  `http://app.<domain>` is served unencrypted.
- Fix: issue the certificate (or reuse an existing one) **before** rendering `ssl.conf` and
  before starting nginx; render `ssl.conf` for the same `api.${domain}` used by certbot in
  every call site (`prepare_nginx_config`, `verify_deployment`, `setup-ssl.sh`); add a
  port-80 server block for `app.${domain}` (301 to `https://app.${domain}`) and a
  `www.<domain>` → apex redirect; make `verify_deployment` fail the install (non-zero) when
  `/health` is unreachable instead of warning.

---

### [MINOR] Images are pushed and `:latest` moved before the Trivy gate runs

- Area: release hygiene
- Where: `.github/workflows/ci.yml:348-359` and `:413-424` (`push: can_push`, `tags:
  …latest…`), gate at `:535-545` in the later `security` job.
- Condition: a push to `main`/`v*` with `can_push=true` publishes `sha-*`, `v*` and `latest`
  before `security` scans them; if Trivy finds a HIGH/CRITICAL the workflow turns red and
  deploy is blocked, but the vulnerable image is already in the registry and `latest` has
  moved. Anyone pulling `:latest` (or a stale deploy host) gets the unscanned image.
- Fix: build in `docker-*` without pushing (`load: true` or `outputs: type=registry` only in
  a post-scan job), run Trivy on the local image, and push in a job that `needs: [security]`;
  never move `:latest` until the gate passes.

### [MINOR] Ops docs contradict the code in several places (runbook/monitoring/DR docs don't exist)

- Area: documentation / operability
- Where: `AGENTS.md:83` and `AGENTS PROFILE/MEMORY.md:412` describe Trivy findings as advisory,
  while `ci.yml:535-545` fails the job (`steps.trivy-*.outcome != success`).
  `docs/BLUE_GREEN_DEPLOYMENT.md:132-134` lists smoke endpoints `/api/v1/health` and
  `/api/v1/ready`, but `scripts/deploy-blue-green.sh:193-206` checks `/health`, `/ready`, `/`.
  `docs/BLUE_GREEN_DEPLOYMENT.md:183-185,262` tells operators to inspect `.previous_version`,
  a file the script never writes (`ACTIVE_VERSION_FILE` / `ACTIVE_COLOR_FILE`,
  `deploy-blue-green.sh:20-21`). `docs/BLUE_GREEN_DEPLOYMENT.md:301-302`,
  `docs/SSL_CERTIFICATES.md:393`, `docs/END_USER_INSTALL.md:487` link to
  `docs/DISASTER_RECOVERY.md`, `docs/OPERATIONS_RUNBOOK.md`, `docs/MONITORING_ALERTING.md` —
  none of the three files exist (`docs/` has 16 files, none of those; there is no
  `*runbook*` anywhere in the repo).
- Consequence: an on-call operator follows links to missing pages and checks files that are
  never produced during an incident.
- Fix: correct the Trivy status wording, align the smoke-test table and the state-file names
  with the script, and either add `docs/OPERATIONS_RUNBOOK.md` (deploy, rollback, restart,
  restore, alert response) or remove the dead links.

### [MINOR] Dependabot does not watch the images defined in the root Compose files

- Area: dependency hygiene / image scan pipeline
- Where: `.github/dependabot.yml:71-99` only adds Docker entries for `/backend` and
  `/backend/frontend-react`, yet its comment (`:72-73`) says `postgres:15-alpine` was the
  motivation. `postgres:15-alpine` (`docker-compose.prod.yml:4`), `redis:7-alpine` (`:25`),
  `nginx:alpine` (`:142`), `ollama/ollama:0.9.6` (`:131`) all live in `/`, which has no
  `docker-compose` Dependabot entry.
- Consequence: the production database/cache/proxy base images are never bumped by
  Dependabot; they stay on whatever tag was typed, drifting from the patched versions.
- Fix: add a `package-ecosystem: "docker-compose"` update for `directory: "/"` (or convert
  to pinned digests) so those images get weekly PRs like the app images do.

### [MINOR] GitHub Actions bootstrapper defaults `DOCKER_USER` to a personal Docker Hub namespace

- Area: environment hygiene
- Where: `scripts/configure-github-actions.sh:92` `DOCKER_USER="${DOCKER_USER:-powerrangeranikg}"`
  (prompted at `:93-94`, then `set_variable DOCKER_USER` at `:138`).
- Condition: an operator running the documented bootstrapper and pressing Enter sets the
  repository variable to that personal namespace. This contradicts the stated contract
  ("Docker Compose requires an explicit DOCKER_USER; no personal-account fallback is
  permitted", `AGENTS.md:82`), and the same hardcoded namespace is still in
  `docs/BLUE_GREEN_DEPLOYMENT.md:286`, `docs/END_USER_INSTALL.md:190,458`,
  `docs/GITHUB_SECRETS.md:23-24`.
- Fix: make the prompt have no default and fail if empty (mirroring the compose `${DOCKER_USER:?}`
  fail-closed behaviour), and replace the personal namespace in docs with a placeholder.

### [MINOR] Image builds are not reproducible, so "build once, promote one immutable artifact" is only true for the pushed digest

- Area: repeatable deploy
- Where: `backend/Dockerfile:18,34` (`python:3.11-slim`), `:56-59` (unbounded
  `pip>=26.2.0`, `setuptools>=84.1.0`, `wheel>=0.46.2` installed from the network at build
  time), `backend/frontend-react/Dockerfile:10,22` (`node:24-alpine`, `nginx:alpine`), `:24`
  (`apk upgrade --no-cache`).
- Condition: rebuilding the same commit on a later date resolves newer OS packages and pip
  wheels, producing a different digest. Combined with the rollback finding above (rebuilding
  an old tag to roll back), the artifact you "rolled back to" is not the artifact that ran
  before.
- Fix: pin base images by digest (`FROM python:3.11-slim@sha256:…`) and let Dependabot's
  Docker ecosystem bump them; drop `apk upgrade --no-cache` in favour of rebuilt base digests;
  bound the pip/setuptools/wheel installs to exact versions; treat the pushed digest as the
  only deployable reference.
