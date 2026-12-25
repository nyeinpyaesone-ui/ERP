# Acceptance grading — ERP SOLUTION (phase 4 QA → phase 5 fix)

Graded against `ACCEPTANCE.md` using executed GitHub Actions evidence on head
`57506b08` (PR #215). No tests, builds, migrations, browsers, or containers were run
locally (host policy: GitHub Actions only). Phase-5 fixes are committed to the working
tree at `b6797a7f + phase-5 edits` and await a fresh CI run for verification.

**Evidence run:** [CI run 51703600325](https://github.com/nyeinpyaesone-ui/ERP/actions/runs/51703600325)
on `57506b08` — `completed/success` (phase-4 baseline; NOT the phase-5 change set):

| Job | ID | Result |
|---|---|---|
| Secret Scan (Gitleaks) | 159830607656 | success |
| Deploy Configuration | 159830608098 | success |
| Code Quality | 159830607961 | success (Ruff clean; Black clean; MyPy advisory 267 pre-existing errors; compose configs render; backup silent-skip repro confirmed) |
| Tests | 159830608021 | success (Alembic 001→009 on fresh PostgreSQL; 311 tests passed; 59.04% coverage) |
| Frontend Build | 159830608208 | success (ESLint 0 errors; 7 test files / 108 tests passed; Vite build succeeded) |
| Browser QA (desktop + mobile) | 159830608110 | success (14 screenshots; all scripted checks true) |
| Build Backend Image | 159831127929 | success |
| Build Frontend Image | 159830941076 | success |
| Security Scan | 159831451828 | success (no HIGH/CRITICAL on built images) |
| Deploy to Staging / Production | 159832061579 / 159832061611 | skipped on PR by design (not deployment evidence) |

Browser evidence is committed from the run artifact (`qa-browser-evidence-51703600325`)
to `audits/browser-journey.json` and `audits/screenshots/`.

## Phase 5 fix status (committed, CI evidence pending)

Phase-5 closes the two FAIL criteria (AC-9 backup/restore → CRIT-1, AC-10 deploy config → MAJ-9/MAJ-8/MAJ-10) and all remaining verified majors (MAJ-1…MAJ-7, MAJ-11, MAJ-12). The AC-3/AC-7 PARTIALs carry into phase 5 via the non-admin browser journey and Search contract alignment. No acceptance grade is updated here until a real CI run on the phase-5 head reports green; per host policy nothing is claimed passed without `gh run view` evidence.

| Criterion | Phase-4 grade | Phase-5 change | Phase-5 verdict |
|---|---|---|---|
| AC-9 backup/restore | FAIL | `backup.sh`/`restore.sh`/`lib.sh`/`install.sh` rewritten (no `-p` override, dump-fail-nonzero, `.env*`/`ssl/` tarball exclusion, active-color restart, scheduled drill) | pending CI evidence |
| AC-10 deploy configuration | FAIL | Compose forwards all Settings; QEMU pinned; publish-after-scan `publish-images` job; rollback `rollback-production` job; provenance + semver checks | pending CI evidence |
| AC-3 route protection | PARTIAL | Browser journey adds non-admin registration → login → `/settings` redirect assertion | pending CI evidence |
| AC-7 search flow | PARTIAL | `Search.jsx`/`Search.test.jsx` align to API shape (`entity_type`/`entity_id`/`content_preview`) with result links | pending CI evidence |

## Criteria (phase-4 baseline)

- **AC-1 (auth success) — PASS.** ...
- **AC-2 (auth failure) — PASS.** ...
- **AC-3 (route protection) — PARTIAL.** ... carries into phase 5.
- **AC-4 (desktop primary journey) — PASS.** ...
- **AC-5 (mobile primary journey) — PASS.** ...
- **AC-6 (internal links) — PASS.** ...
- **AC-7 (search flow) — PARTIAL.** ... carries into phase 5.
- **AC-8 (API health and migrations) — PASS.** ...
- **AC-9 (backup and restore) — FAIL.** → fixed in phase 5, pending CI.
- **AC-10 (deploy configuration) — FAIL.** → fixed in phase 5, pending CI.
- **AC-11 (protected API / token clearing) — PASS.** ...
- **AC-12 (unknown route) — PASS.** ...

## Criteria

- **AC-1 (auth success) — PASS.** Browser QA job 159830608110 logged in with the
  bootstrapped superadmin, stored the bearer token (`validLogin: true`), and rendered
  `Dashboard` with `nav[aria-label="Main menu"]` (`audits/screenshots/desktop-dashboard.png`,
  `mobile-dashboard.png`).
- **AC-2 (auth failure) — PASS.** Wrong password returned HTTP 401
  (`invalidLoginStatus: 401`), no token was stored, and the login form remained
  (`invalidLoginRejected: true`, `desktop-login.png`, `mobile-login.png`).
- **AC-3 (route protection) — PARTIAL.** Signed-out navigation to `/` rendered the login
  form instead of data (browser QA). Backend RBAC tests in the 311-test suite
  (`test_route_permissions.py`) assert unprivileged roles receive 403. The frontend
  `RequireRole` redirect for a signed-in, under-privileged role was inspected in static
  code (`App.jsx:30-65,88-108`) but not executed in a browser; no test mocks a non-admin
  role navigating to an admin-only route.
- **AC-4 (desktop primary journey) — PASS.** At 1280×800 Browser QA loaded Dashboard,
  CRM, Inventory, Projects, and Search with HTTP 200 and expected `h1` headings
  (`desktop-dashboard.png`, `desktop-crm.png`, `desktop-inventory.png`,
  `desktop-projects.png`, `desktop-search.png`); sidebar navigation resolved.
- **AC-5 (mobile primary journey) — PASS.** At 390×844 Browser QA opened the drawer
  (`aside#primary-navigation` left ≥ 0 after transition, `mobileNavOpens: true`),
  captured `mobile-dashboard-nav-open.png`, dismissed it, loaded the same five pages at
  HTTP 200 with headings, and measured no horizontal overflow
  (`mobileNoHorizontalOverflow: true`; 7 mobile screenshots).
- **AC-6 (internal links) — PASS.** Browser QA crawled all 18 same-origin hrefs exposed by
  the shell/dashboard (`/`, `/ai-chat`, `/analytics`, `/bulk-import`, `/crm`, `/documents`,
  `/finance`, `/hr`, `/integrations`, `/inventory`, `/llm-manager`, `/migrations`,
  `/permissions`, `/projects`, `/reports`, `/search`, `/settings`, `/workflows`); every
  one returned HTTP 200, `brokenLinks: []`, `internalLinks200: true`.
- **AC-7 (search flow) — PARTIAL.** Search is protected and reachable; entering a query
  rendered the empty state without error (`searchExposesResultsOrEmpty: true`,
  `desktop-search.png`, `mobile-search.png`). However the seeded QA database contains no
  indexed search rows, so the result-present state and a result click were not exercised.
  Static review also found the result card contract is misaligned: `Search.jsx` reads
  `result.type`, `result.id`, `result.description`, while `SearchService.search()` returns
  `entity_type`, `entity_id`, `content_preview` (new minor finding in `audits/verified.md`).
- **AC-8 (API health and migrations) — PASS.** `Tests` job ran `alembic upgrade head`
  from 001 through 009 on a fresh PostgreSQL 15 service and 311 tests passed. Browser QA
  job bootstrapped admin, polled `GET /health` until success (`backend ready on attempt 3`),
  started Vite, and authenticated via the API. Unauthenticated/expired token protection is
  covered by `test_auth.py` assertions returning 401.
- **AC-9 (backup and restore) — FAIL.** Code Quality job ran
  `bash scripts/qa/repro_backup_silent_skip.sh` and confirmed the verified critical:
  backup prints `PostgreSQL not running, database backup skipped (env + manifest continue)`,
  writes `database.skipped`, prints `Backup Complete!`, and exits 0 because deploy creates
  Compose project `erp-solution` while backup queries `production-blue`/`staging-blue`; the
  tarball excludes neither `.env*` nor `ssl/`, and restore docs target the wrong project.
- **AC-10 (deploy configuration) — FAIL.** `Deploy Configuration` and Code Quality
  validated both env templates render with `docker compose config --quiet`, and images
  build/scan green. But the verified major findings stand: production Compose never
  forwards the documented Settings (Stripe/SMTP/TTL values silently ignored), and the
  arm64 publish path lacks `docker/setup-qemu-action`, so multi-arch publishing would fail.
  No real publish occurred on this PR run (`can_push=false` by design).
- **AC-11 (protected API / token clearing) — PASS.** Browser QA observed HTTP 401 for bad
  credentials with `localStorage.token === null`; `api/axios.js` 401 interceptor removes
  `token` and sets `location.href = '/login'`; backend auth unit tests cover 401 token
  rejection (`test_auth.py` refresh/revocation cases and invalid-token decode paths).
- **AC-12 (unknown route) — PASS.** Browser QA navigated to `/not-a-real-route`; the SPA
  returned 200 and redirected to `/` (`unknownRouteRedirectsHome: true`) with Dashboard
  rendered, matching `App.jsx` catch-all `<Navigate to="/" replace />`.

## Summary

| Result | Criteria |
|---|---|
| PASS | AC-1, AC-2, AC-4, AC-5, AC-6, AC-8, AC-11, AC-12 (8) |
| PARTIAL | AC-3, AC-7 (2) |
| FAIL | AC-9, AC-10 (2) |

The two FAILs map to the verified critical (backup/restore, 1) and verified major
(findings in `audits/verified.md`, including deploy Settings and QEMU). `audits/verified.md`
holds the full triaged ledger: 1 critical · 12 major · 14 minor (including the AC-7 search
contract minor added during acceptance grading).
