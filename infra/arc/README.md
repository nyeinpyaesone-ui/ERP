# ERP SOLUTION — ARC self-hosted runner package

Systematically organized configuration for GitHub Actions Runner Controller
(ARC `gha-runner-scale-set` **0.15.1**) targeting `nyeinpyaesone-ui/ERP` with
ephemeral **rootless DinD** runners sized from the repository's real build
requirements, plus a pre-installed ERP toolchain image.

## File layout

| Path | Purpose |
|---|---|
| `README.md` | This index, quickstart, verification status |
| `AUDIT-supplied-values.md` | Line-by-line audit of the supplied values YAML vs ARC 0.15.1 schema; security/resource/operational tradeoffs; alternatives |
| `controller-values.yaml` | Controller chart values: single-namespace scope, least-privilege securityContext, resources |
| `values-erp.yaml` | Repo-specific scale-set values: `erp-arc`, rootless DinD, pinned-shape images, requests/limits, bounded `emptyDir`, anti-affinity |
| `WORKFLOW_CHANGES.md` | Exact `runs-on` migration with fork-PR guard, toolchain alignment, cutover/rollback checklist |
| `workflows/erp-arc-routing.fragment.yml` | Reference-only `runs-on` fragment (outside `.github/workflows`, never auto-loaded) |
| `scripts/install.sh` | Idempotent controller + scale-set install/upgrade with K8s ≥1.29 and secret prechecks, `ARC_DRY_RUN=1` support |
| `scripts/validate.sh` | Offline static validation (YAML, shell syntax, schema invariants, secret scan) |
| `runner-image/Dockerfile` | Optional custom runner image with Python 3.11 venv, Node 24 + lockfile deps, `gh`, `jq`, psql/redis clients, Playwright Chromium |

## Prerequisites

1. Kubernetes **≥ 1.29** (native sidecar `initContainers` with `restartPolicy: Always`), `helm` 3, `kubectl`, `jq`.
2. GitHub App installed on `nyeinpyaesone-ui/ERP` with **Repository**: `Actions (read)`, `Administration (read/write)`, `Metadata (read)`; or a PAT with `repo` (full control). See `AUDIT-supplied-values.md` §3.
3. Secret in the release namespace (`arc-runners`), never committed:
   ```sh
   kubectl create namespace arc-runners
   kubectl create secret generic erp-arc-github -n arc-runners \
     --from-literal=github_app_id='<app-id>' \
     --from-literal=github_app_installation_id='<installation-id>' \
     --from-file=github_app_private_key=<app-private-key.pem>
   ```
4. Build and publish the optional pre-installed runner image (from repo root):
   ```sh
   docker buildx build --platform linux/amd64,linux/arm64 \
     -f infra/arc/runner-image/Dockerfile \
     -t ghcr.io/nyeinpyaesone-ui/erp-arc-runner:latest --push .
   ```
   The three upstream images (`ghcr.io/actions/actions-runner`,
   `docker:dind-rootless`) and the Dockerfile base are already pinned to
   `@sha256:...` digests (2026-12-26). After publishing the custom image, replace
   its remaining `:latest` reference in `values-erp.yaml` with its digest from
   `crane digest ghcr.io/nyeinpyaesone-ui/erp-arc-runner:latest`.

## Install / upgrade

```sh
# Offline-friendly chart render (needs helm + OCI pull, no cluster mutation)
ARC_DRY_RUN=1 infra/arc/scripts/install.sh

# Install or upgrade controller (watchSingleNamespace=arc-runners) + scale set
infra/arc/scripts/install.sh
```

## Validate

```sh
infra/arc/scripts/validate.sh
```

Then enable the workflows gradually: set repository variable
`ERP_ARC_RUNNER=erp-arc` after applying `WORKFLOW_CHANGES.md`; deleting the
variable rolls every job back to `ubuntu-latest` without a workflow edit.
Fork PRs remain on `ubuntu-latest` by construction.

## Verification status (honest)

- **Verified locally (static):** `validate.sh` YAML/shell/schema/secret checks;
  ARC chart contract and values keys checked against upstream
  `actions/actions-runner-controller` 0.15.1 (`Chart.yaml`, `values.yaml`,
  `_helpers.tpl`, `autoscalingrunnerset.yaml`, `githubsecret.yaml`,
  `scaler.go`, `authenticating-to-the-github-api.md`).
- **Not verified here:** `helm template`, cluster install, runner image build,
  or live CI execution — this host has no Docker daemon, `helm`, or `kubectl`,
  and repository policy forbids local builds/tests/containers. All runtime
  verification runs through the cluster host and GitHub Actions.
