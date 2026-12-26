# Workflow changes for ERP ARC runners

All changes are opt-in and reversible: the routing expression below is already
applied to all 13 jobs in `.github/workflows/ci.yml` and all 3 jobs in
`.github/workflows/dev-workspace.yml`. Until the repository variable
`ERP_ARC_RUNNER` is set to `erp-arc`, every job continues to run on
`ubuntu-latest`. Fork pull requests **never** get the self-hosted label.

## 1. Safe `runs-on` routing (applied to `ci.yml` and `dev-workspace.yml`)

Expression used on every migrated job:

```yaml
runs-on: ${{ ((github.event_name != 'pull_request' && github.event_name != 'pull_request_target') || github.event.pull_request.head.repo.full_name == github.repository) && (vars.ERP_ARC_RUNNER || 'ubuntu-latest') || 'ubuntu-latest' }}
```

Why this expression:
- Non-PR events (push, `workflow_dispatch`, `workflow_run`) → uses `vars.ERP_ARC_RUNNER` when defined.
- Same-repo PRs → uses `vars.ERP_ARC_RUNNER`.
- Fork PRs and `pull_request_target` → always `ubuntu-latest`, so untrusted code cannot execute on cluster-hosted runners with access to the `arc-runners` network.
- `vars.ERP_ARC_RUNNER` unset → `ubuntu-latest` everywhere (zero-risk rollout/rollback).

A ready-to-copy fragment is in `workflows/erp-arc-routing.fragment.yml`.

### Scope recommendation

| Workflows | Migrate? | Reason |
|---|---|---|
| `ci.yml` (`test`, `browser-qa`, `frontend-build`, `docker-backend`, `docker-frontend`, `security`, `publish-images`, deploy jobs) | **Yes** | Need Docker daemon, Postgres/Playwright, Python 3.11 + Node 24 toolchain |
| `dev-workspace.yml` (`cache-control`, `build-image`, `remote-code`) | **Yes** | Need `gh` CLI, `jq`, Docker buildx, Python/Node pre-installed |
| `codeql.yml`, `monitoring.yml`, `release.yml`, `ghcr-publish.yml`, `pr-map-reduce-orchestrator.yml`, `opencode.yml` | **No (keep `ubuntu-latest`)** | No DinD requirement; GitHub-hosted runners give stronger isolation for scanning, signing and agent execution |

## 2. Pre-installed toolchain alignment

`ghcr.io/actions/actions-runner:latest` does not ship the ERP toolchain. Build
`infra/arc/runner-image/Dockerfile` and publish it to GHCR, then set the
`runner.image` in `values-erp.yaml` to the immutable digest. The image bakes:

- Python 3.11 venv with `backend/requirements-dev.txt` (pytest, ruff, black, coverage)
- Node 24 + `backend/frontend-react` `npm ci` from the lockfile
- `gh` CLI + `jq` for `cache-report`/`cache-purge`
- `postgresql-client`, `redis-tools`, Playwright Chromium OS libraries
- `sudo` for `npx playwright install --with-deps chromium` (or drop `--with-deps` once baked)

`actions/setup-python` and `actions/setup-node` can stay in the workflows:
`cache: pip` / `cache: npm` still work via the Actions cache service, and the
baked interpreter/deps act as the fast path.

## 3. Caches, multi-arch and secrets

- Actions caches (`type=gha` in `ci.yml`, `opencode-cli-*` in `dev-workspace.yml`) are stored by the GitHub cache service, **not** on the ephemeral runner pod, so `cache-report`/`cache-purge` keep working without persistent runner disks. Keep `GH_TOKEN` and `OPENCODE_API_KEY` as repository secrets.
- `docker/setup-qemu-action` + `docker/build-push-action` with `platforms: linux/amd64,linux/arm64` work against the rootless DinD socket via `DOCKER_HOST=unix:///run/user/1001/docker.sock`. Increase `dind` CPU limit to `4` if QEMU amd64→arm64 builds exceed the 30–45 min job timeouts.
- Cosign keyless signing (`ghcr-publish.yml`) stays on `ubuntu-latest`; if ever moved to ARC, `id-token: write` works but is unnecessary.
- Never put `DOCKER_TOKEN`, `OPENCODE_API_KEY`, or GitHub App private keys in `values-erp.yaml` or `controller-values.yaml`. Use the `erp-arc-github` Kubernetes Secret.

## 4. Cutover checklist

1. Install controller + scale set (`scripts/install.sh`), verify `kubectl get autoscalingrunnerset -n arc-runners` and listener pod Ready.
2. Trigger `dev-workspace.yml` with `action=cache-report` on `main` or a protected branch to prove `gh` + `jq` inside the runner.
3. Run `ci.yml` on a branch with `ERP_ARC_RUNNER=erp-arc` set as a repository variable; watch `test`, `browser-qa`, `docker-backend`, `security`.
4. Confirm fork PRs still resolve to `ubuntu-latest` (check `runs-on` in job logs).
5. Rollback = delete variable `ERP_ARC_RUNNER` (or set empty); no workflow edit needed.
