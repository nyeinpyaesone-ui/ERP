# ERP SOLUTION — Positioning (phase 0)

Drafted at adoption time from README.md / STATUS_CHECKLIST.md for owner confirmation.
This is the phase-0 artifact; the owner confirms each section before any gate advances.

- **Problem** — growing businesses run CRM, HR, inventory, finance, manufacturing, POS and
  e-commerce on disconnected spreadsheets and tools; ERP SOLUTION puts them on one
  AI-assisted platform.
- **ICP (who it's for)** — operations-heavy small and mid-sized businesses (retail/POS,
  distribution, light manufacturing) that need one integrated system, not enterprise-priced
  suites.
- **Category** — AI-powered open-source ERP platform (web PWA + mobile, self-hostable).
- **Differentiators** — why this vs the obvious alternatives:
  - 12 integrated modules on one codebase (Core, BI Dashboard, Retail POS, Manufacturing/MRP,
    E-commerce, Mobile App, Integration, Knowledge System, DevOps/CI-CD, Kubernetes scaffold).
  - AI layer: RAG engine, agent orchestration, LLM service and forecast engine.
  - Web PWA (Vite/React) plus Expo mobile app, with English and Myanmar locales.
  - Open source (MIT) and self-hosted via Docker Compose, with blue-green deploy scripts and
    pinned-action CI/CD.
- **Anti-goals** — what this deliberately will NOT do (scope fence):
  - Not a no-code app builder or marketplace.
  - Not a Kubernetes-first product: the current production path is Docker Compose blue-green;
    the K8s tree is a separate, non-CI-integrated scaffold.
  - Not a claim of third-party security certification without evidence.
- **Honest limits** — where it's weak / what it doesn't claim:
  - Production deployment has not been triggered yet: STATUS_CHECKLIST.md still lists missing
    SSH keys, host/user values, known_hosts, and domain variables in GitHub.
  - The mobile app is unverified and never built in CI (per AGENTS.md).
  - No ship QA audit has been run on this codebase yet.
- **Success metric** — the single number that says "this worked":
  Pending owner confirmation at phase-0 sign-off.

## ⛔ Owner sign-off (gate 0)
- [ ] Owner confirms problem, ICP, and category.
- [ ] Owner confirms differentiators, anti-goals, honest limits and success metric.

Record the sign-off (with date) in `.ship/state.yml` before running the phase-0 gate.
