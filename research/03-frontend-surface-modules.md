# 03 — Frontend Surface Modules (PWA)

## Method
- Source: `backend/frontend-react/src` (routes, pages, API client, tests, config files).
- No local build/test run (host constraint); CI evidence referenced from MEMORY/gh.

## App surface

### Routing / guards (`src/App.jsx`)
- Auth-gated app: unauthenticated -> `Login`; authenticated -> `Layout` + routes.
- `RequireRole` guard:
  - waits for auth loading; redirects to `/login` if no user.
  - when `allowedRoles` non-empty, allows only matching legacy `user.role` (case-insensitive) or `*`; otherwise redirects to `/`.
- Route map (page -> path -> guard):
  - Dashboard `/` (auth only)
  - CRM `/crm` (auth)
  - HR `/hr` (admin/superadmin/manager)
  - Inventory `/inventory` (auth)
  - Finance `/finance` (admin/superadmin/manager)
  - Projects `/projects` (auth)
  - Reports `/reports` (admin/superadmin/manager)
  - Analytics `/analytics` (admin/superadmin/manager)
  - AIChat `/ai-chat` (auth)
  - Documents `/documents` (auth)
  - Workflows `/workflows` (admin/superadmin/manager)
  - Integrations `/integrations` (admin/superadmin)
  - Settings `/settings` (admin/superadmin)
  - BulkImportExport `/bulk-import` (admin/superadmin)
  - MigrationManager `/migrations` (admin/superadmin)
  - Permissions `/permissions` (admin/superadmin)
  - LLMManager `/llm-manager` (admin/superadmin)
  - Search `/search` (auth)
  - fallback `*` -> `/`

**Observation:** frontend authorization is legacy-role based (`user.role`), while backend has RBAC catalogue/role-permission system. This is a drift risk (UI gating and API gating may diverge).

### API/data access
- `src/api/axios.js`: single shared axios instance (`baseURL = import.meta.env.VITE_API_URL || '/api/v1'`).
  - Request interceptor injects bearer token from `localStorage`.
  - Response interceptor redirects to `/login` on 401 except auth endpoints (`/auth/login|register|refresh`).
- `src/api/single-client.test.js` (per AGENTS): enforces pages/contexts do not import axios directly or define per-page `API_URL`.
- Known exception (per AGENTS/inspection): `AIChat.jsx` uses `fetch` for streaming — compatible with the stated rule as written.

### Page/module inventory (19 page components)
- Core ops: Dashboard, CRM, HR, Inventory, Finance, Projects.
- Intelligence/reporting: Reports, Analytics, Search.
- AI: AIChat, LLMManager.
- Platform/admin: Documents, Workflows, Integrations, Settings, BulkImportExport, MigrationManager, Permissions.
- Auth: Login.

### Test surface
- Frontend test files (8): `App.test.jsx`, `api/axios.test.js`, `api/single-client.test.js`, `components/Layout.test.jsx`, `contexts/AuthContext.test.jsx`, `pages/Login.test.jsx`, `pages/Search.test.jsx`, `test/service-worker.test.js` (`src/test/setup.js` is test setup, not a test file).
- Inference: tests cover app shell/auth/client/routing contracts and a couple of pages, not full page-level behavior.

## UX/module maturity signals (inference)
- **Strength:** clear module-per-page mapping mirrors backend domains; shared API client centralizes auth/401 handling; route guard exists.
- **Gaps / risks:**
  - Role checks are coarse legacy-role checks in UI; backend RBAC is richer. A user may see/lose UI inconsistently with API permissions.
  - No evidence of per-permission UI gating (catalogue-aware) in the scanned entrypoint.
  - AIChat streaming path uses `fetch` (special case) — must keep auth/error handling consistent with axios interceptor behavior.
  - Page tests are sparse relative to 19 page components; regressions in module pages likely caught late.

## Contract points to preserve
- `VITE_API_URL` is the only frontend env contract (default `/api/v1`).
- Shared axios instance is the enforced client for pages/contexts.
- Route paths are stable user-facing module entry points; backend mount prefixes must remain aligned.
