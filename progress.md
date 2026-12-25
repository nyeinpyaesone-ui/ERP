# Progress

> Dated changelog — newest entries on top. When it disagrees with the code, trust the code and
> update this file. Add a `## YYYY-MM-DD` section per meaningful change (what changed, why, result,
> pipeline phase).

## 2026-12-25 — Phase 4 QA executed on GitHub Actions and graded
- CI run `51703600325` at `57506b08` completed success on PR #215: Gitleaks, Deploy Configuration, Code Quality, Tests (Alembic 001→009, 311 passed), Frontend Build (108 passed), both image builds, Browser QA, and Trivy security scan; deploy jobs skipped on PR by design.
- Fixed QA-blocking regressions: removed unmaintained `passlib` in favor of direct `bcrypt` hashing with explicit 72-byte validation (`d71ee13c`), corrected backup repro Compose project matching (`a2333d32`), waited for the mobile drawer transition in the Playwright journey (`57506b08`).
- Added desktop (1280×800) + mobile (390×844) Playwright Browser QA job with committed evidence (`audits/browser-journey.json`, 13 screenshots): 18/18 internal links HTTP 200, invalid login 401 with no token, mobile drawer opens, no horizontal overflow, unknown route redirects home.
- Executed backup repro in CI confirms the verified critical (silent skip, exit 0, wrong Compose project); added `audits/acceptance.md` grading AC-1..AC-12 (8 PASS, 2 PARTIAL, 2 FAIL), triaged minors into `ROADMAP.md` Next, and recorded verified findings: 1 critical · 12 major · 14 minor.
- Phase 4 gate routing: findings present → next phase is Fix (5).

## 2026-12-24 — Phase 3 build gate passed
- Fixed SQLAlchemy pin, duplicate migration (005→009), Tenant model, RBAC test schema, frontend lucide icon, and lint formatting.
- Verified alembic 001→009, 297 backend tests, ruff/black clean, 108 frontend tests, frontend lint/build pass, gitleaks clean.
- Phase 3 gate passed; next phase is QA (4).

## Pending
### Urgent

### Backlog

## Deploy log
| Date | What shipped | Result | Rollback point |
|---|---|---|---|
