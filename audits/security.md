# Security audit — ERP SOLUTION (phase 4 QA expert panel)

Scope: `.ship/context/5750ab6f9a0a/4-qa.yml` changed files (`backend/Dockerfile`,
`backend/frontend-react/Dockerfile`, `.github/dependabot.yml`, `.github/workflows/ci.yml`,
`README.md`, `progress.md`, the 6 test files, `vitest.config.ts`) plus the minimal
surrounding code those files lock down (`AuthContext`/`Login`/`App`/`Layout`,
`app/services/token_store.py`, `app/knowledge/service.py`, `app/routers/auth.py`,
`app/auth.py`) and the docs that define the CI deploy contract.

Branch `opencode/workspace` vs `origin/main`. No tests/linters/builds/containers were
executed locally (host policy); every finding below is static, with a concrete path or
condition. No secret values are reproduced here.

## Summary: 0 critical · 3 major · 4 minor

---

### [MAJOR] Production/staging deploy secrets are repository-scoped, so any writable branch can exfiltrate them via `workflow_dispatch`

- Where: `.github/workflows/ci.yml:14-29` (`on.workflow_dispatch`), `:76-88` (`config`
  job reads `secrets.PRODUCTION_SSH_PRIVATE_KEY`, `PRODUCTION_KNOWN_HOSTS`,
  `STAGING_SSH_PRIVATE_KEY`, …), `:728` (key handed to `ssh-agent`);
  `docs/GITHUB_SECRETS.md:45` ("These secrets must currently be repository-level Actions
  secrets").
- Weakness: the deploy SSH keys are repository-level Actions secrets, not
  environment-level secrets. Repository secrets are visible to **every** workflow run from
  **any** ref of the repository (only fork `pull_request` runs are excluded).
  `workflow_dispatch` is enabled on this workflow, and GitHub runs the workflow file
  version from the dispatched ref. GitHub Environment protection (`environment:
  production`, deployment-ref policy `v*`) only constrains jobs that declare that
  environment — it does not gate repository secrets.
- Attack path: a collaborator with push access (no ability to merge to `main`, no
  environment approval required) pushes branch `x` containing an edited
  `.github/workflows/ci.yml` with one extra step that prints/curls
  `${{ secrets.PRODUCTION_SSH_PRIVATE_KEY }}`, then runs
  `gh workflow run ci.yml --ref x`. The run reads the repository secret and the attacker
  now holds the production deploy key → SSH to the production host as the deploy user.
  The `config` job's pre-detection is the reason given for repo-scoping, so this is
  structural, not a one-line bug.
- Fix: store `PRODUCTION_*` / `STAGING_*` secrets as **environment** secrets bound to the
  `production` / `staging` environments, and reference them only in jobs that declare
  `environment: production|staging`. Replace the `config` job's secret-presence detection
  with a non-secret repository variable flag (e.g. `vars.DEPLOY_STAGING_ENABLED`) or move
  the availability check into the environment-scoped jobs themselves. Add at least one
  required reviewer to the `production` environment (see MINOR/MAJOR below).

### [MAJOR] Production deploy is authorized by any `v*` tag with no provenance check and no reviewer configured by default

- Where: `.github/workflows/ci.yml:686-690` (`startsWith(github.ref, 'refs/tags/v')`),
  `:716-724` (tag regex `^v[0-9A-Za-z][0-9A-Za-z._-]{0,127}$`), `:691`
  (`environment: production`); `docs/GITHUB_SECRETS.md:188-196` (bootstrapper creates
  the `production` environment with a `v*` ref policy and **no** required reviewers);
  `CONSTITUTION.md:22` ("Owner sign-off gates cannot be self-approved … hardest at
  provisioning and deploy").
- Weakness: nothing verifies that the dispatched tag points at a reviewed/merged commit
  on `main`, and the regex accepts any `v`+alphanumeric string (`v1`, `vtest`,
  `vulnerable`). The only remaining gate is the external `production` environment, which
  the repo's own bootstrapper leaves without required reviewers.
- Attack path: anyone with write access (or a leaked write PAT) creates tag `v1` on an
  unreviewed branch commit, then dispatches CI on that tag with `deploy_production=true`.
  The `docker-backend`/`docker-frontend` jobs build images **from that commit**
  (`context: ./backend`, `context: ./backend/frontend-react`), the Trivy gate scans those
  images, and `deploy-production` ships them; no approval step stops it.
- Fix: tighten the validation regex to a semver shape
  (`^v[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.-]+)?$`), add a pre-deploy step that asserts
  `git merge-base --is-ancestor "${{ github.sha }}" origin/main` and that the tagged
  commit's CI run on `main` succeeded, and make `scripts/configure-github-actions.sh`
  refuse to enable production unless the `production` environment has a required
  reviewer (self-approval already blocked by GitHub when the reviewer ≠ dispatcher).

### [MAJOR] Token-revocation denylist latches fail-open for the process lifetime

- Where: `backend/app/services/token_store.py:17-31` (`_get()` sets module-global
  `_disabled = True` on the first error), `:34-37` (`_fail()`), `:59-69` (`is_revoked`
  returns `False` once disabled); callers `backend/app/auth.py:74-76` (revocation check
  in `decode_token`) and `backend/app/routers/auth.py:118-124` (refresh rotation),
  `:133-154` (`logout`); behaviour now locked in by the new test
  `backend/app/tests/unit/test_token_store.py:29-42`, `:54-62`, `:77-84`.
- Weakness: one transient Redis failure anywhere in the process lifetime permanently
  disables both `revoke()` and `is_revoked()` — there is no retry, no backoff, no TTL on
  `_disabled`. `revoke()` then returns `False` and `logout` reports `{"revoked": false}`
  with HTTP 200, which the client ignores (`AuthContext.logout` only clears
  `localStorage`). Note the fail-open-on-outage policy is documented as intentional; the
  defect is that a *single* blip never recovers.
- Attack path: during a blue-green cutover, Redis restart/failover, or a transient
  network error on the first auth request after boot, `_disabled` flips to `True`.
  From then on: (1) `POST /api/v1/auth/logout` succeeds but the bearer token keeps
  working on `GET /api/v1/auth/me` until its `exp` (default
  `ACCESS_TOKEN_EXPIRE_MINUTES = 1440` → 24 h, `app/config.py:31`); (2) `POST
  /api/v1/auth/refresh` rotates without denylisting the spent refresh `jti`, so a stolen
  refresh token stays replayable for `REFRESH_TOKEN_EXPIRE_DAYS = 7` (`config.py:32`).
- Fix: do not latch permanently — record `_disabled_until = monotonic() + backoff` and
  retry `from_url`/`ping` afterwards (or reset the flag on a timer); and make the
  rotation/revocation path fail closed: if `token_store` is unavailable, `refresh` should
  return 503 rather than silently skipping denylisting, and `logout` should surface the
  failure instead of returning `revoked: false` with 200.

---

### [MINOR] Deploy jobs stage scripts in a predictable `/tmp` path on the target host

- Where: `.github/workflows/ci.yml:630-656` (staging) and `:750-775` (production) —
  `DEPLOY_TMP="/tmp/erp-deploy-${GITHUB_RUN_ID}"`, remote
  `mkdir -p '${DEPLOY_TMP}' && tar -xzf - -C '${DEPLOY_TMP}'`, then
  `install -D -m 0755 "$DEPLOY_TMP/scripts/deploy-blue-green.sh" scripts/deploy-blue-green.sh`.
- Weakness: `mkdir -p` on a fixed, guessable directory in the world-writable `/tmp` does
  not verify ownership or mode; the tarball is extracted into wherever that path points
  (existing dir or symlink), and the deploy script is then installed from it.
- Attack path: an unprivileged local user already on the staging/prod host pre-creates
  `/tmp/erp-deploy-<run_id>` (run IDs are sequential) owned by them, or as a symlink; the
  workflow's `tar -xzf -` extracts into it and `install` copies attacker-supplied
  `scripts/deploy-blue-green.sh` over the real one, executing as the deploy user on the
  next line. Requires an existing local account, hence MINOR.
- Fix: create the staging directory with `mktemp -d` and `chmod 700` on the remote, use
  its path for the run, or avoid temp files entirely by piping each file via
  `ssh host 'install -m 0755 /dev/stdin scripts/deploy-blue-green.sh' < scripts/deploy-blue-green.sh`.

### [MINOR] Dependabot `docker` coverage does not include the root Compose images it claims to monitor

- Where: `.github/dependabot.yml:71-100` (two `docker` entries: `/backend` and
  `/backend/frontend-react`) vs the comment at `:72-73` ("python:3.11-slim,
  node:24-alpine and **postgres:15-alpine** could go months without a patch PR") and
  `docker-compose.prod.yml:4,25,142` (`postgres:15-alpine`, `redis:7-alpine`,
  `nginx:alpine`) plus `docker-compose.yml:4,22,74`.
- Weakness: no `docker` entry targets the repository root, so the Dependabot `docker`
  ecosystem never inspects `docker-compose.prod.yml` / `docker-compose.yml`; the
  production Postgres/Redis/nginx base images remain unpatched with no update PRs, which
  is the exact gap the comment says was closed.
- Fix: add a `docker` (and/or `docker-compose`) ecosystem entry with `directory: "/"`, or
  correct the comment if root Compose images are intentionally unmonitored.

### [MINOR] Backend runtime image ships network/DB client tooling

- Where: `backend/Dockerfile:38-41` — runtime stage installs
  `libpq5 postgresql-client redis-tools curl wget ca-certificates`.
- Weakness: `curl`, `wget`, `psql` and `redis-cli` are not needed at runtime (the
  container's only processes are the entrypoint, alembic and uvicorn) and give any
  post-compromise attacker out-of-the-box tooling to exfiltrate data and pivot to the
  database/Redis using the credentials already present in the environment
  (`DATABASE_URL`, `REDIS_URL` from `/opt/erp-solution/.env.*`).
- Fix: drop `curl`, `wget`, `postgresql-client`, `redis-tools` from the runtime stage
  (replace the healthcheck with a Python one-liner or the existing `/health` probe).

### [MINOR] Base images and build-time package installs are unpinned (supply-chain / reproducibility)

- Where: `backend/Dockerfile:18,34` (`FROM python:3.11-slim` by tag), `:56-59`
  (`pip install --upgrade "pip>=26.2.0" "setuptools>=84.1.0" "wheel>=0.46.2"` — open
  ranges fetched from PyPI at build time), `:22-26` (unversioned `apt-get install`);
  `backend/frontend-react/Dockerfile:10,22,24` (`node:24-alpine`, `nginx:alpine`,
  `apk upgrade --no-cache`); `backend/requirements.txt` exact-pinned but installed without
  `--require-hashes` (`backend/Dockerfile:31`).
- Weakness: the "build once, promote one immutable artifact" contract is preserved, but
  who builds the artifact can shift silently: a re-tagged `python:3.11-slim` /
  `nginx:alpine`, an upstream `apk upgrade` or a newer `pip>=26.2.0` wheel changes the
  image contents between builds of the same commit, and nothing verifies a checksum
  (no `--require-hashes`, no digest pinning).
- Fix: pin `FROM` lines by digest (`python:3.11-slim@sha256:…`, `nginx:alpine@sha256:…`,
  `node:24-alpine@sha256:…` — Dependabot updates digests natively), install the base
  pip/setuptools/wheel trio at exact versions, and add hashes to `requirements.txt`
  (`pip install --require-hashes -r requirements.txt`).

---

## Notes (checked, not findings)

- `backend/app/knowledge/service.py` is parameterised throughout (`:query`,
  `:query_embedding`, `:category_id`, `:limit`) and every query filters
  `is_published = TRUE`; it has **no router caller** (grep: referenced only by
  `app/knowledge/service.py` and the new unit test), so it is not reachable over HTTP
  today. `KnowledgeQuery` (`service.py:7-11`) places no bounds on `limit` — worth
  clamping before it is wired to a route.
- Frontend route guards (`App.jsx:32-65`) are UI-only; the new `App.test.jsx` locks the
  client matrix. Server-side enforcement was not re-audited here (out of diff scope).
- `backend/frontend-react/src/contexts/AuthContext.jsx:71` keeps the access token in
  `localStorage` and the new test (`AuthContext.test.jsx:41`) asserts it. No
  `dangerouslySetInnerHTML`/`eval` sink exists under `src/` (grep clean) and the CSP in
  `scripts/lib.sh:619` (`script-src 'self'`) limits XSS surface, so this is a known
  design tradeoff rather than a new regression; move to `HttpOnly` cookies if XSS risk
  must be eliminated.
- `backend/frontend-react/src/components/Layout.jsx:131,139,143` reads `user?.name`, but
  the API `UserResponse` (`backend/app/schemas/auth.py:20-28`) returns `full_name`;
  `Layout.test.jsx:14` mocks `{ name: 'Alex' }`, so the test passes while the real UI
  always falls back to "User". Functional mismatch, not security.
- nginx security headers (`X-Frame-Options`, CSP, HSTS) **are** emitted: the generated
  TLS server block in `scripts/lib.sh:616-620` adds them at `server{}` level and no
  location re-declares `add_header`, so they are inherited. Not a finding.
