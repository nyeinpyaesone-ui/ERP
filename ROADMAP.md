# ERP SOLUTION Roadmap

## Current Status: v1.0.0 (Released)
✅ 12 modules, 275 files, full CI/CD, production deployment ready

## Next (from phase-4 QA minor triage)
- [ ] Trivy `ignore-unfixed: true` removes unfixed CRITICAL/HIGH findings from SARIF upload as well as the failure gate
- [ ] Pin base images and build-time Python/OS packages so image builds are reproducible
- [ ] Align Global Search result cards with the API fields (`entity_type`, `entity_id`, `content_preview`) and add result navigation
- [ ] Replace hardcoded `python3.11` Dockerfile assertion paths with runtime-derived paths
- [ ] Correct ops docs (dead links, wrong smoke endpoints, stale state-file names, wrong Trivy wording)
- [ ] 9 further verified minors are recorded in `audits/verified.md` (knowledge fallback filters, gitleaks Go prerequisite, duplicated test branch, predictable deploy temp dir, runtime image tooling, push-before-scan ordering, root Compose Dependabot coverage, personal `DOCKER_USER` default, `user.name` vs `full_name`)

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
