# Progress

> Dated changelog — newest entries on top. When it disagrees with the code, trust the code and
> update this file. Add a `## YYYY-MM-DD` section per meaningful change (what changed, why, result,
> pipeline phase).

## 2026-12-26 — Published reusable dev workspace image; close published-image smoke gap

- PR #235 pinned upstream ARC runner/DinD images to verified multi-arch digests; main CI `51991449035` success at `98854870`, `infra/arc/scripts/validate.sh` PASSED (only remaining mutable upstream ref is the custom `erp-arc-runner:latest`).
- `dev-workspace.yml` dispatch `51991496409` (`build-image`, `publish_image=true`) succeeded (6m56s): public multi-arch `ghcr.io/nyeinpyaesone-ui/erp-dev-workspace:latest` + `:sha-9885487`, index digest `sha256:0a02924ac217de1567b881762b9fc7ed397838a208e83983dd6c774bc9926d89`, `linux/amd64` + `linux/arm64` + provenance attestations.
- Gap found: the published image was only manifest-inspected (`Smoke-test pre-installed toolchain` was gated on `publish_image != true`). Fixed in PR #236: smoke test now always runs against the immutable `:sha-<short>` tag, pulling the amd64 variant after publish, and checks `/opt/erp-deps/frontend/node_modules` plus the Python/Node/DB CLI versions. Recorded the verified publish in `docs/DEV_WORKSPACE.md` and added it to `docs/README.md` Layer 1.
- PR #236 merged (squash `d42a4682`, PR CI `51994261576` fully green) and the published-image smoke path is now **empirically verified**: dispatch `51994705837` on `main` at `d42a4682` (`publish_image=true`, 1m4s) — `Smoke-test pre-installed toolchain` and `Verify published GHCR manifest` both ✓ against the just-published artifact (`:sha-d42a468`, pull `--platform linux/amd64`). Push CI `51994699517` + `Publish Signed GHCR Images` `51995191520` both success. Current index digest `sha256:2ba00db5e6d2d1791947c99a14d20fc4fcedb6b4f7d727f0bad2339665e264c8`; `:latest` moved to it from `sha256:0a02924a…`.
- Owner-blocked (unchanged): live ARC rollout (K8s ≥1.29, `helm`/`kubectl`, `erp-arc-github` secret, `ERP_ARC_RUNNER=erp-arc`, publish/pin `erp-arc-runner`), Phase 7 provision (hosts/SSH keys/domains), Phase 2 spec questions.

## 2026-12-25 — Merged owner PO fix; phase 7/8 requirements skill-verified

- Owner's parallel session pushed `df4be13c` (serialize PO number allocation) + `5e8b43e8` (test coverage); merged cleanly as `15c8a8c3` — zero file overlap with the ship records. **CI success at remote head `5e8b43e8`** (run 51779422266 + CodeQL); `repo-guard` OK.
- Phase 7/8 gate requirements verified against `ship-provision`, `ship-deploy` and `erp-ops` skills: phase 7 needs a real host (key-only SSH, firewall, systemd units + backup timer **with restore test**, staging slot, reverse proxy); phase 8 needs the deploy contract (`STAGING_*`/`PRODUCTION_*` env secrets + `*_DOMAIN`/`*_CONFIGURED` vars — all absent, fail-closed) plus manual dispatch on `main`/`v*`. Neither is satisfiable from this session; no gate waiver substitutes for a server.
- Branch **7 ahead of origin** (`098290ee`…`15c8a8c3`), unpushed (permission-gated to owner). Worktree clean.

## 2026-12-25 — Docs layering + execution process; phase-6 records committed

- Added `docs/README.md` (logical layer index: Orientation / Development / Operations / Deployment — files stay in place so existing cross-references keep working) and `docs/EXECUTION_PROCESS.md` (ordered necessary steps from current state to production, each with owner + verification gate).
- Phase-5 handoff backfilled (`098290ee` — the phase-6 pack check was BLOCKED without it); phase-6 artifact + evidence committed (`42844f52`); state pointers recorded (`55b3d66d`).
- Phase-6 gate EXECUTED via `gate_check.py 6 . --apply`: PASS → `current_phase 7`, `last_completed_phase 6`, commit `42844f52`. Checks runbook/ci_generated/backup_plan all true with evidence in `.ship/logs/6-prod-prep/` (gitignored by the repo's `logs/` rule — evidence stays local, as in prior phases).
- `repo-guard` OK (404 tracked files, no nested `.git`); all `docs/README.md` links resolve.
- 4 commits unpushed (push is permission-gated to `ask` and this run is non-interactive — owner runs `git push origin opencode/workspace`). Phase 7 provision blocked on owner inputs: staging/prod hosts, DNS, deploy secrets/variables.

## 2026-12-25 — Phase 6 prod-prep

- Authored the phase-6 artifact `production_runbook.md` (project root): consolidates and references
  the phase-5 ops docs (`OPERATIONS_RUNBOOK.md`, `DISASTER_RECOVERY.md`, `MONITORING_ALERTING.md`,
  `BACKUP_RESTORE.md`) instead of duplicating them; every template box checked or N/A with reason;
  no unrendered template placeholders and no TBDs.
- Gate checks with evidence (`.ship/logs/6-prod-prep/`): **runbook** — artifact complete;
  **ci_generated** — `ci.yml` carries the SHA-pinned gitleaks job + real build/test/lint/trivy
  jobs with no template placeholders (only GH Actions expressions); CI run `51729297084` success
  at remote head `c4c715a1` (live GitHub REST API — this subagent runtime has no shell/gh; see
  `.ship/logs/6-prod-prep/METHOD.md`); **backup_plan** — strategy defined in the runbook
  (`scripts/backup.sh` nightly systemd timer + `scripts/restore.sh` + offsite option); timer
  install + first restore test are phase-7 items by design.
- ⚠️ Local commit blocked in this runtime (no shell): orchestrator must commit runbook + progress +
  logs + handoff (command in `.ship/logs/6-prod-prep/git-state.log`); local branch is also 1
  unpushed commit (`098290ee`) ahead of origin — push needs owner approval.
- ⛔ OWNER items recorded, not fabricated: domain/DNS, staging+production hosts and deploy secrets,
  live keys, Stripe/business verification, WAF/Cloudflare, offsite backup target.
- No push, no deploy (per execution policy); CI verification runs through GitHub Actions only.

## 2026-12-25 — Phase 5 Fix: committed changes, CI run pending

- Phase-5 edits applied to the working tree atop checkpoint `b6797a7f` (~47 modified + 8 untracked files): CI post-scan publish flow + digest pins + monitoring/notifications, Dockerfile pins/runtime trim, rollback thin wrapper around `deploy-blue-green.sh --rollback`, docs alignment + three new ops docs (`OPERATIONS_RUNBOOK.md`, `DISASTER_RECOVERY.md`, `MONITORING_ALERTING.md`), restore active-color restart, frontend/backend fixes and tests, `check_009_models.py` + `check_compose_settings.py` wired into CI quality.
- Fixes all verified majors (MAJ-1…MAJ-12) and the verified critical (CRIT-1): backup/repro/restore no `-p` override with dump-fail-nonzero, `.env*`/`ssl/` tarball exclusion, active-color restart; five ORM models + sync-Session ported purchase_orders/transaction_service; TenancyMiddleware deleted; real auth + require_permission + non-null tenant + Decimal money; deploy secrets environment-scoped; semver tag + merge-base provenance + required reviewer; token_store bounded backoff + fail-closed 503; QEMU setup for multi-arch; Compose forwards all documented Settings; rollback-production job; monitoring.yml 15-min /health+/ready probes; TLS cert-before-render.
- Also: `globalThis` → `window.localStorage`/`window.location` in `axios.js` (ESLint `no-undef` safety); `axios.js` injectable `installInterceptors` with fake-location tests; `Search.jsx`/`Search.test.jsx` aligned to API shape with result links; browser-journey adds non-admin `/settings` redirect + mobile drawer close assertion.
- Audits updated: `verified.md` phase-5 status table; `acceptance.md` phase-5 change/verdict columns (AC-9, AC-10 → pending CI; AC-3, AC-7 carry over); `ROADMAP.md` Next items resolved.
- No CI run yet for the working-tree changes; nothing pushed since checkpoint (local ahead 1 of remote `d96d40ab`). Phase-5 gate predicate (`verified_critical == 0 AND verified_major == 0 AND required_tests_green`) cannot be claimed until a real GitHub Actions run reports green.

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
