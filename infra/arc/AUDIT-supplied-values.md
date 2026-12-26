# Audit — supplied ARC runner scale-set values vs current schema

**Baseline:** ARC `gha-runner-scale-set` Helm chart **0.15.1** (`Chart.yaml` appVersion 0.15.1, upstream commit `177dda4d`, 2026-12-25) and `nyeinpyaesone-ui/ERP` workflows on branch `opencode/workspace` at `58509639`.

## 1. Repository build requirements (evidence)

| Source | Requirement | Impact on runner sizing |
|---|---|---|
| `.github/workflows/ci.yml` `test` (45 min) | `postgres:15` service container + `alembic upgrade head` + `pytest --cov=app` | Working Docker daemon, ~2–4 GiB RAM, ≥10 GiB scratch |
| `.github/workflows/ci.yml` `browser-qa` (35 min) | Postgres service + `pip install -r requirements.txt` + `npm ci` + `npx playwright install --with-deps chromium` | `sudo` inside runner for `--with-deps`, extra ~1 GiB for Chromium |
| `.github/workflows/ci.yml` `docker-backend`, `docker-frontend`, `security`, `publish-images` (30–45 min) | `setup-qemu` + `setup-buildx`, `linux/amd64,linux/arm64`, `type=gha` cache, Trivy `v0.76.2` | CPU-heavy QEMU emulation; Docker layer storage on `dind-home`; ≥20 GiB ephemeral |
| `.github/workflows/dev-workspace.yml` `cache-control` | `gh api repos/.../actions/caches` + `jq` | `gh` CLI must be in runner image (ARC base runner image does not guarantee it) |
| `.github/workflows/dev-workspace.yml` `build-image`, `remote-code` | Multi-arch image build; Python 3.11 + Node 24 + OpenCode CLI | Pre-baked toolchain avoids per-job downloads |
| `backend/Dockerfile`, `backend/frontend-react/Dockerfile`, `.devcontainer/Dockerfile` | Digest-pinned bases; `npm ci` from lockfile; Python 3.11 venv | Must match runner host arch (`linux/amd64` or `linux/arm64`), no x86-only tools |

## 2. Supplied YAML vs current ARC schema

| Supplied value | Current ARC 0.15.1 contract | Verdict / action |
|---|---|---|
| `githubConfigUrl: "https://github.com/actions/actions-runner-controller"` | `githubConfigUrl` must be the target repo/org/enterprise (`autoscalingrunnerset.yaml:72` `required`) | **Wrong target.** Set `"https://github.com/nyeinpyaesone-ui/ERP"`. |
| `githubConfigSecret: my-super-safe-secret` | String form = **name of a pre-existing Kubernetes Secret in the release namespace** with `github_token` or GitHub App keys (`values.yaml:33-44`, `githubsecret.yaml`). Map form renders a Secret from values. | **Misleading.** Not a token. Create secret `erp-arc-github` in `arc-runners` and reference its name; never put credentials in values. |
| `maxRunners: 5` | Hard cap on `min(minRunners + assignedJobs, maxRunners)` (`cmd/ghalistener/scaler/scaler.go`) | **Keep 5** — matches CI fan-out; enforce node capacity. |
| `minRunners: 0` | Idle count; no scheduled overrides in `AutoscalingRunnerSet` API | **Keep 0** for cost; raise to 1 only if cold-start latency is unacceptable. |
| `runnerGroup: "my-custom-runner-group"` | Must be an existing group; custom groups are organization-level | **Change to `"default"`** (repo is under a user account, no custom runner groups). |
| `runnerScaleSetName: "my-awesome-scale-set"` | Registered as a System label that `runs-on` matches (`autoscalingrunnerset_controller.go`) | **Rename to `"erp-arc"`** and align workflows. |
| `containerMode` absent, `template.spec` fully specified | Correct: chart `values.yaml:117-118` says leave `containerMode` empty when customizing the template | **Keep as-is.** |
| `init-dind-externals` with `ghcr.io/actions/actions-runner:latest` | Matches chart `_helpers.tpl` `dind-init-container` | **Keep**; pinned by digest in `values-erp.yaml`; added securityContext + resources. |
| `init-dind-rootless` (`runAsUser: 0`, `docker:dind-rootless`) | Upstream rootless setup (`/dind-etc/passwd`, `subuid`/`subgid`, `chown /dind-home`) | **Keep**; add `allowPrivilegeEscalation: false` and resource limits, but **do not drop ALL capabilities** here — `cp -a /etc/.` and `chown` need `CHOWN`/`FOWNER`/`DAC_OVERRIDE`. |
| `dind` initContainer with `restartPolicy: Always` + `startupProbe` | Chart 0.15.1 uses native sidecars **only on Kubernetes ≥ 1.29** (`autoscalingrunnerset.yaml`) | **Version-gate.** On K8s < 1.29 remove `restartPolicy`/`startupProbe` and place `dind` in `containers`. |
| `runner.securityContext.privileged: true` | Runner only needs `DOCKER_HOST` to talk to the DinD socket; `privileged` belongs on `dind` | **Set `privileged: false`** plus `runAsNonRoot`, `seccompProfile: RuntimeDefault`, `capabilities.drop: [ALL]`. |
| Missing `RUNNER_WAIT_FOR_DOCKER_IN_SECONDS` | Chart default sets `"120"` so runner waits for `dockerd` readiness | **Add `"120"`.** |
| All 5 `emptyDir` volumes unbounded (`{}`) | `emptyDir` lives on node disk (`/var/lib/kubelet/pods`); Docker data root is `$HOME/.local/share/docker` on `dind-home` | **Add `sizeLimit`** (20Gi `work`, 20Gi `dind-home`, memory-backed small limits for externals/sock/etc). |
| No `resources` on any container | Scheduler cannot enforce CPU/RAM; noisy-neighbor and OOM risk during QEMU builds + Playwright | **Add requests/limits** (`values-erp.yaml`). |
| `:latest` image tags | Mutable tags break reproducibility and supply-chain pinning | Upstream runner/DinD images **pinned by digest** (`@sha256:...`); only the custom `erp-arc-runner` image remains mutable until built and published. |
| No `imagePullPolicy` | Defaults to `Always` for `:latest`, causing pulls every pod | **Set `IfNotPresent`**, especially with digest pins. |
| No anti-affinity / topology spread | Multiple heavy CI pods can land on one node | **Add preferred podAntiAffinity** on `app.kubernetes.io/name: erp-arc`. |

## 3. Security, resource and operational tradeoffs

### Security
- **Privilege boundary:** rootless `dind` still needs `privileged: true` for user-namespace/rootlesskit operations, so runner pods fall under Kubernetes PodSecurity **baseline**, not `restricted`. Removing `privileged` from the `runner` container and confining init containers with `seccompProfile: RuntimeDefault` shrinks the attack surface but does not make the pod `restricted`-compliant.
- **Fork PRs on a public repo:** `runs-on: erp-arc` lets an untrusted fork PR schedule a job on cluster-hosted runners. Mitigations in `WORKFLOW_CHANGES.md`: gate the self-hosted label on same-repo events, keep `pull_request_target` off self-hosted runners, keep workflow `permissions` minimal, and never mount cluster service accounts into runner pods (chart creates a no-permission service account by default).
- **Auth:** a GitHub App with repository `Actions: read`, `Administration: read/write`, `Metadata: read` is preferred over a PAT (`repo` full control). Store credentials only in the `erp-arc-github` Kubernetes Secret or External Secrets, never in values.yaml or git.
- **Controller scope:** `flags.watchSingleNamespace: arc-runners` limits the controller's Role/RoleBinding to one namespace (`docs/adrs/2023-04-11-limit-manager-role-permission.md`).

### Resources (per runner pod, `maxRunners: 5`)
| Container | CPU request / limit | Memory request / limit | Notes |
|---|---|---|---|
| `init-dind-externals` | 100m / 500m | 128Mi / 512Mi | Copies runner externals once per pod |
| `init-dind-rootless` | 100m / 500m | 64Mi / 256Mi | `/etc` + subuid/subgid setup |
| `dind` | 500m / 2 | 1Gi / 4Gi | Raise CPU limit to 4 for faster QEMU multi-arch |
| `runner` | 1 / 4 | 2Gi / 8Gi | Covers `pytest`, `npm ci`, Vite, Trivy CLI |
| Ephemeral disk | — | `work` 20Gi + `dind-home` 20Gi | Bounded; up to ~40Gi/pod worst-case |

Worst-case cluster budget at 5 runners: **~20 CPU requests / ~40 CPU limits**, **~15 GiB requests / ~60 GiB memory limits**, **~200 GiB ephemeral** across nodes. Size nodes or lower `maxRunners` accordingly; prefer memory limits over strict CPU limits if build latency matters (CPU throttling slows `npm ci`/QEMU).

### Operations
- **Cache persistence:** runner pods are ephemeral (`emptyDir`), so GHA Actions caches (`type=gha` in `ci.yml`, `opencode-cli-*` in `dev-workspace.yml`) remain the durable cache layer. `dev-workspace.yml` `cache-report`/`cache-purge` continue to work when `gh` + `jq` are baked into the runner image.
- **Cold start:** `minRunners: 0` means a listener detects a job, ARC creates a pod, and `startupProbe` waits up to 24 × 5s = 120s for `dockerd`; expect ~30–90s before first step on an empty node. Pre-pulled images on nodes reduce this.
- **K8s version:** native sidecar initContainers (`restartPolicy: Always`, `startupProbe`) require Kubernetes ≥ 1.29. On older clusters use `containerMode.type: dind` (chart handles version detection) or move `dind` to `containers`.

## 4. Alternatives

| Alternative | When to choose | Tradeoff |
|---|---|---|
| `containerMode.type: dind` (chart-managed rootful DinD) | Fastest setup; no custom template | Rootful `dockerd`, still privileged, unbounded `emptyDir`, no baked ERP toolchain |
| `containerMode.type: kubernetes` (K8s job containers via runner-container-hooks) | Strict security / PodSecurity `restricted` desired | Requires privileged controller-attached RBAC for runner pods, a dynamic `ReadWriteOnce` PVC (`kubernetesModeWorkVolumeClaim`), and `containerMode.kubernetesModeAdditionalRoleRules`; service containers run as K8s pods, not sibling Docker containers |
| GitHub-hosted `ubuntu-latest` + Codespaces/devcontainer image | No cluster to operate (current state) | No cluster maintenance, GitHub-minute billing, no custom network/egress control |
| Dedicated VM runners (blue-green host from `scripts/deploy-blue-green.sh`) | Already provisioned production hosts | Stateful runners need cleanup between jobs; weaker isolation than per-job pods |

## 5. Validation and install

See `README.md`, `scripts/validate.sh`, `scripts/install.sh`, and `WORKFLOW_CHANGES.md`.
