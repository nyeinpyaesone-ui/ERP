# Phase 4 QA gate — ERP SOLUTION

- Phase: `4_qa`
- Graded: 2026-12-25
- Evidence head: `57506b08` (PR #215), CI run [51703600325](https://github.com/nyeinpyaesone-ui/ERP/actions/runs/51703600325)
- Run state re-verified via GitHub API: `completed/success`; 11 jobs, 9 success, Deploy to Staging/Production `skipped` on PR (not counted as deploy evidence)
- Artifacts reviewed: `ACCEPTANCE.md`, `audits/acceptance.md`, `audits/verified.md`, `audits/{security,devops,backend}.md`, `audits/browser-journey.json`, `audits/screenshots/` (13 PNGs), `.github/workflows/ci.yml`, `scripts/qa/repro_backup_silent_skip.sh`, `backend/frontend-react/qa/browser-journey.mjs`, `.ship/logs/4-qa/51703600325.md`, `ROADMAP.md`, `progress.md`

```
score: 93
threshold: 80
verdict: PASS
reasons:
  - Functional/eval run with results: 15/15 — CI run 51703600325 confirmed success via API (Tests: Alembic 001→009 on fresh PostgreSQL, 311 tests, 59.04% coverage; Frontend Build: 108 tests, ESLint 0 errors, Vite build; Code Quality: Ruff/Black clean, both Compose templates render; images built; Trivy gate green). Deploy jobs correctly identified as skipped-on-PR, not claimed as deploys.
  - Acceptance criteria checked: 15/15 — ACCEPTANCE.md now exists with core promise, primary path, AC-1..AC-12 and unwanted cases; audits/acceptance.md grades every criterion with per-criterion executed evidence (8 PASS, 2 PARTIAL, 2 FAIL) and the FAILs map to the verified critical and majored findings.
  - UI browser journey (desktop+mobile, links, primary path): 13/15 — real Playwright job 159830608110 passed on CI (desktop 1280x800 + mobile 390x844), 13 screenshots committed matching the uploaded `qa-browser-evidence-51703600325` artifact (1.01 MB), 18/18 internal links HTTP 200 (`brokenLinks: []`), unknown-route redirect and no-overflow checks asserted by the job script. Deduct: mobile drawer close/toggle-back is clicked but never asserted; one duplicate dashboard entry inflates JSON viewport count to 14 vs 13 committed files; signed-in under-privileged role redirect (RequireRole) is not browser-walked.
  - Adversarial/innocent cases checked: 13/15 — invalid credentials verified 401 with no token stored, signed-out `/` shows login, unknown route redirects home, 401 clears token (AC-11), backup silent-skip executed in CI. Deduct: populated search results path untested (seeded DB has no indexed rows, graded PARTIAL), non-admin role guard only inspected statically, no browser check of expired-token flow.
  - Findings have checkable location + repro: 15/15 — every entry in audits/verified.md carries file:line locations (or concrete docs lines) plus a reproduction/condition; panel audits security/devops/backend likewise are path-and-line specific and no secret values are reproduced.
  - Criticals verified, not just claimed: 13/15 — the critical is backed by an executed CI step (`Run backup silent-skip QA repro`, job 159830607961 success), script asserts exit 0, `database.skipped`, wrong Compose project `production-blue`, and misleading `Backup Complete!`. Deduct: the same critical's `.env*`/`ssl/` tarball-leak and broken restore-doc commands remain static-only in the executed repro; acceptance wording presents them alongside the executed confirmation.
  - No fabricated/padded findings: 9/10 — dedup ledger records 2 exact duplicates merged and 0 dropped/fabricated; new Search.jsx vs SearchService contract minor added during acceptance grading is traceable to source. Deduct: minor bookkeeping inconsistencies (devops header "6 major" vs 5 enumerated, corrected in ledger; "14 screenshots" phrasing vs 13 files), no padding found.
blocking: none
```

Notes for downstream: gate passes on QA evidence quality, not on product health — 1 verified critical and 12 majors remain open and route to phase 5 Fix (backup/restore, deploy Settings forwarding, QEMU for arm64, and the backend major cluster).
