# ERP Development Workspace (Reusable Container + Remote Control)

A pre-installed, pre-configured ERP development workspace that runs identically in
VS Code Dev Containers, GitHub Codespaces, and as a published GHCR image. Toolchain
and dependencies are baked into the image (not installed on first boot), so the
workspace is ready to write ERP code immediately.

## What is pre-installed

| Layer | Contents | Source |
|---|---|---|
| OS / user | Debian bookworm, Node.js 24, `node` user (uid 1000), git | `mcr.microsoft.com/devcontainers/javascript-node:24-bookworm` (multi-arch amd64/arm64) |
| Python | Python 3.11 + `/opt/erp-venv` with `backend/requirements-dev.txt` (pytest, ruff, black, pytest-cov, …) | `.devcontainer/Dockerfile` |
| Frontend | `/opt/erp-deps/frontend/node_modules` from `npm ci` (committed lockfile) | `.devcontainer/Dockerfile` |
| CLI tools | `postgresql-client`, `redis-tools`, `make`, `jq`, plus `gh` CLI and Docker-outside-of-Docker via devcontainer features | `.devcontainer/Dockerfile`, `.devcontainer/devcontainer.json` |
| Build context | Repo root, whitelisted to the four dependency manifests by `.dockerignore` (no `.env`/`.git`/`venv`/`node_modules` sent to the builder) | `.dockerignore` |
| Editor | VS Code Python/ESLint/YAML/Docker extensions, pytest config, port forwarding (8000/3000/5432/6379/11434) | `.devcontainer/devcontainer.json` |

`.devcontainer/setup.sh` (`postCreateCommand`) symlinks `/opt/erp-venv` → `backend/venv`
and `/opt/erp-deps/frontend/node_modules` → `backend/frontend-react/node_modules`, creates
`backend/static` + `backend/uploads`, and generates matching root `backend/.env` files with
a fresh random `SECRET_KEY` (never overwriting existing `.env` files).

## Start a workspace

- **GitHub Codespaces:** "Code → Codespaces → Create codespace on main". Codespaces reads
  `.devcontainer/devcontainer.json`, builds the image, applies features, and runs setup.
- **Local VS Code Dev Containers:** `Dev Containers: Reopen in Container` with the Docker
  extension (requires a working Docker daemon; not available on the proot/Termux host).
- **CLI / custom Codespaces using the published image:** the multi-arch image is published
  at `ghcr.io/nyeinpyaesone-ui/erp-dev-workspace:latest` (floating default); pin to an
  immutable `:sha-<short>` tag or index digest from the last verified publish in the
  verification record below. Build with
  `devcontainer build --workspace-folder . --image-name ghcr.io/nyeinpyaesone-ui/erp-dev-workspace:latest`
  and set `"image": "ghcr.io/nyeinpyaesone-ui/erp-dev-workspace:latest"` in a devcontainer
  override. Devcontainer features (`gh`, Docker) are applied by the devcontainer
  CLI/Codespaces on top of the image; the raw Dockerfile image contains the baked language
  toolchains only.

Inside the workspace: `make test`, `make lint`, `make guard`,
`docker compose up -d postgres redis`, `cd backend && . venv/bin/activate && uvicorn app.main:app --reload`.

## Automated control via GitHub Actions

`.github/workflows/dev-workspace.yml` is `workflow_dispatch`-only (triggerable by users
with write access to the repository). Every `uses:` is pinned to a 40-char SHA.

| `action` | What it does | Key inputs |
|---|---|---|
| `build-image` | Builds `.devcontainer/Dockerfile` with `type=gha,scope=erp-dev-workspace` buildx cache, smoke-tests the pre-installed toolchain on the immutable `:sha-<short>` image (pulling the published amd64 variant when publishing), and optionally publishes multi-arch `ghcr.io/<owner>/erp-dev-workspace:sha-<short>` (+ `:latest`) | `publish_image` (default `false` = local load + smoke test) |
| `cache-report` | Lists Actions runner caches and total bytes in `$GITHUB_STEP_SUMMARY` | `cache_prefix` (empty = all) |
| `cache-purge` | Deletes only caches whose key starts with `cache_prefix`; refuses an empty prefix | `cache_prefix` (required), `dry_run` (default `true`) |
| `remote-code` | On a GitHub-hosted runner with cached Python 3.11 / Node 24 deps, runs `opencode run --auto` with `task_prompt`, commits changes to `workspace/remote-<run_id>-<attempt>` and opens a PR | `task_prompt` (required), `base_ref`, `model`; requires `OPENCODE_API_KEY` and `REMOTE_CODE_DEPLOY_KEY` secrets |

Remote code **never pushes to `main` or `v*`** — it always opens a PR so CI gates
(Gitleaks, Ruff/Black, pytest, vitest, image builds, Trivy) run before merge.

### Dispatch examples

```sh
# 1. Build and verify the dev workspace image (no publish)
gh workflow run dev-workspace.yml --ref main -f action=build-image

# 2. Publish the reusable image to GHCR (uses GITHUB_TOKEN; no extra secret)
gh workflow run dev-workspace.yml --ref main -f action=build-image -f publish_image=true

# 3. Report all Actions runner caches, then dry-run and execute scoped cleanup
gh workflow run dev-workspace.yml --ref main -f action=cache-report
gh workflow run dev-workspace.yml --ref main -f action=cache-purge -f cache_prefix=opencode-cli-
gh workflow run dev-workspace.yml --ref main -f action=cache-purge -f cache_prefix=opencode-cli- -f dry_run=false

# 4. Remote-control ERP code creation (opens a PR)
gh workflow run dev-workspace.yml --ref main -f action=remote-code \
  -f task_prompt="Add a unit test for the /api/v1/health endpoint"
```

## Optional self-hosted ARC runners

To run the same pre-installed toolchain on Kubernetes-hosted Actions runners instead of
GitHub-hosted `ubuntu-latest`, use the systematically organized package in
[`infra/arc/README.md`](../infra/arc/README.md): `values-erp.yaml` (rootless DinD,
bounded storage, resources), `controller-values.yaml`, optional
`runner-image/Dockerfile`, `scripts/install.sh`, `scripts/validate.sh`, and
`WORKFLOW_CHANGES.md` (fork-PR-safe `runs-on` routing via `vars.ERP_ARC_RUNNER`).

## Verification & constraints

- Verified on `main` (`23591c17`, PR #215 merged): CI push run `51969113397` success;
  `dev-workspace.yml` dispatch `51969288307` (`cache-report`) success;
  dispatch `51969436823` (`build-image`, 4m44s) success;
  dispatch `51970333787` (`cache-purge` dry-run) success.
- `remote-code` verified end-to-end on `main` (`3e088e1b`, PR #232 merged): dispatch
  `51980629386` success (1m14s) opened PR #233 with exactly the requested 2-line doc
  change on `workspace/remote-51980629386-1`; `main` was never pushed to directly.
  PR #233 CodeQL analyses passed and main push CI `51980941904` at `138b6fea` succeeded.
- Published GHCR image verified on `main` (`98854870`, PR #235 merged, CI `51991449035`
  success): dispatch `51991496409` (`build-image`, `publish_image=true`, 6m56s) succeeded;
  `docker buildx imagetools inspect` confirmed `linux/amd64` + `linux/arm64` + provenance
  attestations at index digest `sha256:0a02924ac217de1567b881762b9fc7ed397838a208e83983dd6c774bc9926d89`,
  public visibility.
- Published-image smoke path verified on `main` (`d42a4682`, PR #236 merged, push CI
  `51994699517` success): dispatch `51994705837` (`build-image`, `publish_image=true`,
  1m4s) succeeded — `Smoke-test pre-installed toolchain` and `Verify published GHCR
  manifest` both passed against the just-published artifact (pull `--platform linux/amd64`
  from the immutable `:sha-d42a468` tag). Current index digest
  `sha256:2ba00db5e6d2d1791947c99a14d20fc4fcedb6b4f7d727f0bad2339665e264c8`
  (tags `latest`, `sha-9885487`, `sha-d42a468`); the `:latest` tag has moved to this
  digest.
- `infra/arc/scripts/validate.sh` passed offline; upstream ARC runner + DinD images are
  pinned by digest (PR #235). `helm template`, cluster install and live ARC CI remain
  unverified (no K8s/helm/kubectl on this host); the custom `erp-arc-runner:latest` image
  is still unpinned until built and published.
- This host has no Docker daemon and no backend venv; **do not run local tests, builds, or
  containers here**. Verify image build/cache/remote-code through GitHub Actions
  (`gh run watch`, `gh run view --log-failed`).
- Dependabot's `devcontainers` ecosystem tracks base image and feature updates;
  `github-actions` ecosystem tracks pinned workflow SHAs.
- `OPENCODE_API_KEY` and `REMOTE_CODE_DEPLOY_KEY` are only needed for `remote-code`;
  the other three actions use `GITHUB_TOKEN` only. The deploy key is a repo-scoped
  read/write SSH key that bypasses the ref-creation ruleset to push the task branch;
  PR creation still uses `GITHUB_TOKEN`.
- The `remote-code` action always opens a pull request and never pushes directly to
  `main`.
