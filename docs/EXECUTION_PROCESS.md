# Execution Process — Necessary Steps (ordered)

> The ordered execution process from the **current state** to a running, monitored production
> system. Each step names its owner (**OWNER** = project owner only; **AGENT** = can be executed
> here), the action, and the verification that proves it. Steps run strictly in order; a step's
> verification is the gate for the next. Ship-pipeline state lives in `.ship/state.yml`
> (currently: phase 6 prod_prep **passed**, phase 7 provision **pending**).

## Current state (verified 2026-12-25)

- Phase 3 (build), 4 (QA), 5 (fix), 6 (prod-prep) gates **passed**; artifact: `production_runbook.md`.
- Branch `opencode/workspace` has **3 unpushed commits** (`098290ee`, `42844f52`, `55b3d66d`); PR #215 open against `main`.
- CI green on remote head `c4c715a1` (run 51729297084). Deploy jobs fail closed: no staging/production host, no `SSH_PRIVATE_KEY` / `*_KNOWN_HOSTS` secrets, no `*_DOMAIN` variables.
- No container runtime on the dev host — all build/test verification runs through GitHub Actions.

## Step 1 — Publish the pipeline records (OWNER runs; AGENT-prepared)

- **Action:** `git push origin opencode/workspace` (permission-gated; must be run by the owner or an interactive session).
- **Verify:** `git status -sb` shows in-sync with origin; PR #215 checks re-run green on the new head.

## Step 2 — Provide infrastructure inputs (OWNER only — cannot be fabricated)

Per `production_runbook.md` §Remaining before scale and [GITHUB_SECRETS.md](GITHUB_SECRETS.md):

1. **Staging host**: SSH-reachable server; dedicated non-root deploy user + key pair (never a personal key).
2. **Domain/DNS**: staging hostname (and production hostname when ready); DNS A/AAAA records or a delegate the agent can use for ACME.
3. **Production host** (may follow staging) with the same separation rules.
4. **Live keys if billing is in scope**: Stripe account + webhook endpoint; business verification.

- **Verify:** owner supplies hostnames, deploy user, and key material out-of-band (values never pasted into chat, commits, or logs).

## Step 3 — Configure the GitHub deploy contract (OWNER runs the bootstrapper; AGENT verifies)

- **Tool (already exists — do not hand-write `gh secret set` commands):**
  `scripts/configure-github-actions.sh` — the interactive bootstrapper (PR #155), syntax- and
  dependency-checked 2026-12-25. Run it from a terminal on a machine holding the key files.
  It prompts for every value, reads secrets from files/stdin (never argv, never printed), and
  validates: distinct staging/production keys, no passphrases, `known_hosts` entries matching
  the hosts, separate hosts and domains, staging=`main` / production=`v*` deployment policies,
  and ≥1 required reviewer on `production`. Pinned `known_hosts` only — `ssh-keyscan` is banned (D-012).
- **What it sets (names taken from `ci.yml`, not memory):**
  - repo variables: `DOCKER_USER`, `STAGING_DOMAIN`, `PRODUCTION_DOMAIN`, `STAGING_CONFIGURED=true`, `PRODUCTION_CONFIGURED=true`
  - repo secrets: `DOCKER_PAT_BACKEND`, `DOCKER_PAT_FRONTEND` (image publishing)
  - `staging` env secrets: `STAGING_SSH_PRIVATE_KEY`, `STAGING_USER`, `STAGING_HOST`, `STAGING_KNOWN_HOSTS`
  - `production` env secrets: `PRODUCTION_SSH_PRIVATE_KEY`, `PRODUCTION_USER`, `PRODUCTION_HOST`, `PRODUCTION_KNOWN_HOSTS`
- **Current gap (verified 2026-12-25 via `gh`):** repo secrets are `DOCKER_TOKEN`, `GH_TOKEN`,
  `OPENCODE_API_KEY` — ci.yml reads none of these; `DOCKER_PAT_BACKEND`/`DOCKER_PAT_FRONTEND` are
  absent, so Publish Images fails closed. The `staging`/`production` environments hold
  `DOCKER_TOKEN`/`DOCKER_USER`/`GH_TOKEN` — none of the `STAGING_*`/`PRODUCTION_*` names ci.yml
  reads exist. Repo variables have only `DOCKER_USER`, `GH_USER`. Optional notification secrets
  (`SLACK_WEBHOOK_URL`, `DISCORD_WEBHOOK_URL`, `TEAMS_WEBHOOK_URL`, `EMAIL_RECIPIENTS`) are consumed
  by `notify.sh … || true` — fail-open, not blockers.
- **Verify:** `gh secret list --env staging --repo nyeinpyaesone-ui/ERP` (and `--env production`,
  plus repo-level) and `gh variable list` show every name above; then the CI **Deploy Configuration**
  job reports `can_deploy_staging=true` / `can_deploy_production=true` on the next run.

## Step 4 — Phase 7: provision (AGENT executes against the provisioned host)

Per `production_runbook.md` + [PRODUCTION_SETUP.md](PRODUCTION_SETUP.md) + [OPERATIONS_RUNBOOK.md](OPERATIONS_RUNBOOK.md):

1. Host baseline: non-root deploy user, SSH key-only auth, firewall (allow 22/80/443 from needed sources only).
2. Install runtime (Docker Engine + compose plugin, or the native-mode path if the host class forbids containers).
3. Clone/pull the release artifact; place `.env` (chmod 600) from `.env.example` — `SECRET_KEY` identical across backend and compose interpolation.
4. Install backup systemd timer (`scripts/backup.sh` nightly) and monitoring probes (`monitoring.yml` 15-min `/health` + `/ready`).
5. **First restore test** (phase-7 gate item `backup_restore_test`): run `scripts/restore.sh` into an isolated DB and validate.

- **Verify (phase-7 gate checks):** `ssh_key_only`, `firewall`, `services`, `timers`, `backup_restore_test`, `staging_reachable` — recorded in `.ship/state.yml` only after real evidence; gate applied via `gate_check.py 7 . --apply`.

## Step 5 — Phase 8: deploy (AGENT executes; deploys are gated, never automatic)

Per [BLUE_GREEN_DEPLOYMENT.md](BLUE_GREEN_DEPLOYMENT.md):

1. Staging: manual CI dispatch on `main` with `deploy_staging=true` → blue-green deploy → smoke (`/health`, `/ready`, robots/sitemap/redirects, key user flows).
2. Tag `v*` → production dispatch with `deploy_production=true` → same smoke + rollback point recorded in `progress.md` §Deploy log.
3. Rollback path proven: `scripts/deploy-blue-green.sh <env> <version> --rollback`.

- **Verify:** `/health` 200 on both colors before cutover; smoke suite green; deploy log entry with rollback point.

## Step 6 — Phase 9: monitor & iterate (AGENT + OWNER)

Per [MONITORING_ALERTING.md](MONITORING_ALERTING.md):

1. Uptime + alert channels live; one alert fires and is acknowledged (proves the chain).
2. Error/metric review cadence set; `ROADMAP.md` Next items queued from findings.
3. Monthly restore drill scheduled; backup success monitored.

- **Verify:** phase-9 gate checks (`alert_fires`, `error_review`, `metrics_tracked`, `backup_ok`, `docs_updated`, `next_queued`).

## Hard rules carried through every step

- No deploy on a skipped job — a skipped deploy is not deployment success.
- Secrets: names only in docs/commits; values only in GitHub secrets or 0600 `.env` files.
- `ENVIRONMENT` must be exactly `dev|test|prod`; prod refuses placeholder/short `SECRET_KEY` and example DB credentials (fail-closed).
- Verification through GitHub Actions only on this dev host (no local containers).
- Ship gates are executed (`gate_check.py --apply`), never hand-set; ⛔ OWNER items wait for the owner.