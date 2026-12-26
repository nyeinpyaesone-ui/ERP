# ERP SOLUTION Roadmap

## Current Status: v1.0.0 (Released)
✅ 12 modules, 275 files, full CI/CD, production deployment ready

## Next (from phase-4 QA minor triage)
- [ ] Trivy `ignore-unfixed: true` removes unfixed CRITICAL/HIGH findings from SARIF upload as well as the failure gate
- [x] Pin base images and build-time Python/OS packages so image builds are reproducible (phase 5; CI evidence pending)
- [x] Align Global Search result cards with the API fields (`entity_type`, `entity_id`, `content_preview`) and add result navigation (phase 5; CI evidence pending)
- [ ] Replace hardcoded `python3.11` Dockerfile assertion paths with runtime-derived paths
- [x] Correct ops docs (dead links, wrong smoke endpoints, stale state-file names, wrong Trivy wording) (phase 5: `OPERATIONS_RUNBOOK.md`, `DISASTER_RECOVERY.md`, `MONITORING_ALERTING.md` created; endpoints/state names aligned)
- [x] push-before-scan ordering (phase 5: `publish-images` job runs after `security`)
- [x] personal `DOCKER_USER` default removed (phase 5: bootstrapper fails on empty input)
- [x] `user.name` vs `full_name` Layout mismatch (phase 5: reads `full_name`; test updated)
- [x] predictable deploy temp dir (phase 5: remote `mktemp -d` + `chmod 700`)
- [ ] 9 further verified minors are recorded in `audits/verified.md` (knowledge fallback filters, gitleaks Go prerequisite → `gitleaks-system`, duplicated test branch, runtime image tooling, root Compose Dependabot coverage — resolved in phase 5; Trivy SARIF + python3.11 assertions still open)

## v1.1.0 (Q3 2026) — Enhanced AI Features
- [ ] Advanced demand forecasting with ML
- [ ] Natural language query interface
- [ ] Automated report generation
- [ ] AI-powered anomaly detection
- [ ] Multi-language support expansion (Thai, Vietnamese)

## v1.2.0 (Q4 2026) — Mobile & Offline
- [ ] Offline mode for mobile app
- [ ] Push notifications
- [ ] Barcode/QR scanning
- [ ] Biometric authentication
- [ ] Mobile-optimized dashboards

## v1.3.0 (Q1 2027) — Enterprise Features
- [ ] Advanced RBAC with custom roles
- [ ] Audit logging and compliance
- [ ] Data export/import (Excel, CSV, PDF)
- [ ] Multi-currency support
- [ ] Advanced analytics and BI

## v2.0.0 (Q2 2027) — Platform Scale
- [ ] Microservices architecture
- [ ] GraphQL API layer
- [ ] Real-time collaboration
- [ ] Plugin/extension system
- [ ] White-label customization

## Backlog
- [ ] Blockchain integration for supply chain
- [ ] IoT device integration
- [ ] Voice command interface
- [ ] AR/VR inventory visualization
- [ ] Carbon footprint tracking

## Contributing
See [CONTRIBUTING.md](CONTRIBUTING.md) for how to propose features.
