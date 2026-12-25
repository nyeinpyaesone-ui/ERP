# ERP SOLUTION — Acceptance criteria

Created during phase-4 QA from `README.md`, `POSITIONING.md`, and the built application
because the phase-2 `ACCEPTANCE.md` artifact was absent. Every criterion is observable and
is graded with evidence in `audits/acceptance.md`.

## Core promise

Given an active ERP administrator, when they sign in to the web app and use the primary
navigation across the ERP modules, then they reach the authenticated dashboard and module
views, protected routes stay behind authentication/RBAC, and internal links resolve without
errors.

**Primary path (required):** Given an active superadmin, when they sign in with valid
credentials and open Dashboard, CRM, Inventory, Projects, and Search on desktop and mobile,
then each view renders with the application shell, the mobile navigation opens and closes,
and every internal link returns HTTP 200 with no 404s.

## Criteria

- **AC-1 (auth success):** Given an active superadmin, when they submit the valid email and
  password at `/login`, then a bearer token is stored and the Dashboard renders with the
  primary navigation.
- **AC-2 (auth failure):** Given the login form, when a wrong password is submitted, then the
  API responds 401, an error is shown, no token is stored, and the user remains signed out.
- **AC-3 (route protection):** Given no token, when a protected app route is requested, then
  the app shows the login screen instead of authenticated data; an unauthorized role is
  redirected away from admin-only routes.
- **AC-4 (desktop primary journey):** Given the authenticated app at 1280x800, when the user
  visits Dashboard, CRM, Inventory, Projects, and Search, then each page loads its expected
  view and the sidebar navigation remains usable.
- **AC-5 (mobile primary journey):** Given the authenticated app at 390x844, when the user
  opens the navigation drawer and visits the same primary pages, then the drawer toggles and
  the pages render without horizontal layout breakage.
- **AC-6 (internal links):** While authenticated, all internal `<a href="/...">` links
  exposed by the application shell and dashboard shall return HTTP 200 (zero 404s).
- **AC-7 (search flow):** Given the authenticated app, when the user opens Search, types a
  query, and waits for results, then the page shows either matching results or the empty
  state without an error, and a result exposes a working path to its detail view if one
  exists.
- **AC-8 (API health and migrations):** When migrations run on a fresh PostgreSQL database,
  then `alembic upgrade head` succeeds, seed data loads, `GET /health` returns 200, and
  protected auth endpoints require a valid bearer token.
- **AC-9 (backup and restore):** Given a running production stack, when the backup script
  runs, then it produces a non-empty SQL dump or exits non-zero, excludes `.env*` and TLS
  private keys from the source archive, and the documented restore commands target the same
  Compose project the deploy path creates.
- **AC-10 (deploy configuration):** When the production Compose file is rendered from the
  staging/production environment templates, every documented Settings value reaches the
  backend container or is explicitly declared compose-only, and multi-arch image publishing
  has the required emulation setup before an arm64 build runs.

## Unwanted/error cases

- **AC-11:** If a protected API is called without a valid token, then it responds 401 and the
  client clears the stored token and returns to `/login`.
- **AC-12:** If an internal route is unknown, then the SPA redirects to `/` rather than
  rendering a blank page or a 404.
