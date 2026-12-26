# 01 — Module Inventory (Codebase)

## Scope / method
- Source of truth: code + configs in repo (no runtime inspection). 
- Backend: `backend/app/main.py` router mounts, `backend/app/routers/*`, `backend/app/services/*`, `backend/app/models.py`, `backend/app/permissions_catalogue.py`, Alembic versions.
- Frontend: `backend/frontend-react/src/App.jsx`, `src/pages/*`, `src/api/axios.js`, tests.
- Platform: `.github/workflows/*`, `docker-compose*.yml`, `infra/k8s/`, `mobile/`.

## Backend modules (22 mounted routers)

| Mount | Router | Lines (approx) | Permission refs in router | Primary models/tables (by name) | Notes (fact) |
|---|---|---:|---:|---|---|
| `/api/v1/auth` | `auth.py` | 220 | 3 | User, Role | Register/login/refresh/logout/me/password/change; token store denylist; legacy role + RBAC roles. |
| `/api/v1/crm` | `crm.py` | 470 | 18 | Company, Contact, Deal | Largest CRUD module; guarded by `require_permission`. |
| `/api/v1/hr` | `hr.py` | 287 | 9 | Department, Employee | CRUD + list/detail patterns. |
| `/api/v1/inventory` | `inventory.py` | 339 | 9 | Product, InventoryMovement | CRUD/movements. |
| `/api/v1/finance` | `finance.py` | 282 | 7 | Invoice, InvoiceItem, Payment | Invoices/payments. |
| `/api/v1/projects` | `projects.py` | 170 | 9 | Project, Task | CRUD. |
| `/api/v1/purchase-orders` | `purchase_orders.py` | 276 | 5 | Vendor, PurchaseOrder, PurchaseOrderItem, POApproval | PO workflow/approval surface. |
| `/api/v1/ai` | `ai.py` | 263 | 4 | AIConversation/AIMessage (and LLM usage related) | AI chat endpoints; permission refs present. |
| `/api/v1/documents` | `documents.py` | 204 | 5 | Document | Upload/list/download style surface (see router). |
| `/api/v1/reports` | `reports.py` | 151 | 5 | Report | Reporting endpoints. |
| `/api/v1/workflows` | `workflows.py` | 165 | 0 | Workflow, WorkflowStep, WorkflowExecution | Workflow CRUD/execution surface; no `require_permission` refs detected. |
| `/api/v1/payments` | `payments.py` | 117 | 0 | Invoice, Payment | Stripe intent/webhook; uses current-user for intent but no catalogue permission guard detected. |
| `/api/v1/integrations` | `integrations.py` | 138 | 7 | Integration/Webhook related | Guarded. |
| `/api/v1/analytics` | `analytics.py` | 155 | 3 | Forecast/analytics data | Guarded. |
| `/api/v1/admin` | `admin.py` | 120 | 0 | mixed | Admin utilities; no permission ref detected (needs review). |
| `/api/v1/ws` | `websocket.py` | 142 | 0 | n/a | WebSocket realtime channel. |
| `/api/v1/search` | `search.py` | 323 | 0 | SearchIndex/SearchQuery/SearchSuggestion | Search endpoints call `get_current_user` but no catalogue permission guard detected. |
| `/api/v1/permissions` | `permissions.py` | 546 | 30 | Role, Permission, RolePermission, UserRole, FieldPermission, DataPolicy | RBAC management surface; heavily guarded. |
| `/api/v1/llm` | `llm.py` | 839 | 0 | LLMModel, AIConversation, AIMessage, LLMUsage, AIPromptTemplate | Largest router; no `require_permission` refs detected. |
| `/api/v1/jev` | `jev_intercept.py` | 67 | 3 | n/a (file-based events) | Dev-only interception (gated by `JEV_INTERCEPT=1`); guarded. |
| `/api/v1` | `health.py` | 45 | 0 | n/a | Health/readiness (mounted under /api/v1). |
| `` (root) | `health_root.py` | 45 | 0 | n/a | Root health endpoint. |

*Permission refs counted by simple grep for `require_permission`/`Permission` in router; this is a signal, not proof of full coverage.*

## Backend support services (small, concentrated)

| Service | Lines | Responsibility |
|---|---:|---|
| `services/llm_service.py` | 634 | LLM provider interaction/orchestration (largest service). |
| `services/search_service.py` | 495 | Search indexing/query logic. |
| `services/jev_intercept.py` | 335 | Runtime hook/event capture/redaction/write. |
| `services/permissions.py` | 210 | Permission checks / role resolution (single runtime location). |
| `services/transaction_service.py` | 117 | Transaction helper. |
| `services/token_store.py` | 90 | Refresh-token denylist/JTI storage (Redis; fail-open noted in AGENTS). |
| `services/activity_log.py` | 30 | Audit/activity logging helper. |

## Data model (45 classes, single `models.py`)
- Core/tenancy/auth: Tenant, User, Role, Permission, RolePermission, UserRole, FieldPermission, DataPolicy, Setting, ActivityLog, Notification.
- CRM: Company, Contact, Deal.
- HR: Department, Employee.
- Inventory: Product, InventoryMovement.
- Finance: Invoice, InvoiceItem, Payment.
- Projects: Project, Task.
- Procurement: Vendor, PurchaseOrder, PurchaseOrderItem, POApproval.
- Documents/Workflow/Integration: Document, Workflow, WorkflowStep, WorkflowExecution, Webhook, WebhookDelivery, Integration.
- AI/Search/Reporting: LLMModel, AIConversation, AIMessage, LLMUsage, AIPromptTemplate, SearchIndex, SearchQuery, SearchSuggestion, Report, Forecast.

## Frontend modules (Vite/React PWA)
- Pages (19 components): Dashboard, CRM, HR, Inventory, Finance, Projects, Reports, Analytics, AIChat, Documents, Workflows, Integrations, Settings, BulkImportExport, MigrationManager, Permissions, LLMManager, Search, Login (+ page tests for Login/Search).
- Shared plumbing: `src/api/axios.js` (single axios instance, auth interceptor + 401 redirect), `contexts/AuthContext.jsx` (+test), `components/Layout.jsx`, `DataTable.jsx`, `Charts.jsx`, `Skeleton.jsx`.
- Route guards in `App.jsx`: `RequireRole` checks legacy `user.role` (lowercased) client-side; admin/manager gating for HR/Finance/Reports/Analytics/Workflows and admin/superadmin for Integrations/Settings/BulkImport/Migrations/Permissions/LLMManager.

## Non-backend product surfaces
- `mobile/` (Expo, RN/TS): present, has tests/config; no `app.json` detected by AGENTS; not built in CI.
- `infra/k8s/`: kustomize scaffold, not wired to CI.
- `docker-compose.yml` (root): local/dev composition (Postgres/Redis/backend/frontend/Ollama). `backend/docker-compose.yml` nested/unused per AGENTS.

## Evidence notes
- Fact: router/mount/model counts come from code (`main.py`, `models.py`, `routers/`).
- Fact: "permission refs" is a grep-level signal; absence does not equal insecure by itself but is a review target (notably `llm`, `search`, `payments`, `workflows`, `admin`, `websocket`).
- Inference: the codebase is a modular monolith (single FastAPI app + single models file + single frontend bundle), not microservices.
