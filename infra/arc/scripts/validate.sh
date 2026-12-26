#!/usr/bin/env bash
# Offline static validation for the ARC configuration package (no cluster needed).
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
ARC_DIR="${ROOT_DIR}/infra/arc"
FAILED=0

fail() { echo "FAIL: $*" >&2; FAILED=1; }
warn() { echo "WARN: $*" >&2; }
ok()   { echo "OK: $*"; }

for script in "${ARC_DIR}"/scripts/*.sh; do
  bash -n "$script" && ok "bash -n $(basename "$script")"
done

python3 - "$ARC_DIR" <<'PY'
import sys
from pathlib import Path
import yaml

arc = Path(sys.argv[1])
failures = []
warnings = []

yaml_files = sorted(arc.rglob("*.yaml"))
if not yaml_files:
    failures.append("no YAML files found")
for p in yaml_files:
    try:
        yaml.safe_load(p.read_text())
    except Exception as exc:  # noqa: BLE001
        failures.append(f"{p.name}: invalid YAML ({exc})")
    else:
        print(f"OK: YAML parse {p.relative_to(arc)}")

raw = "\n".join(
    p.read_text()
    for p in arc.rglob("*")
    if p.suffix in {".yaml", ".yml", ".sh"} and p.name != "validate.sh"
)
for secret_marker in ("ghp_", "github_pat_", "-----BEGIN", "github_token: \"\""):
    if secret_marker in raw:
        failures.append(f"credential-like literal found ({secret_marker})")

values = yaml.safe_load((arc / "values-erp.yaml").read_text())
if values.get("githubConfigUrl") != "https://github.com/nyeinpyaesone-ui/ERP":
    failures.append("githubConfigUrl does not target nyeinpyaesone-ui/ERP")
if not isinstance(values.get("githubConfigSecret"), str):
    failures.append("githubConfigSecret should be a pre-created secret name (string form)")
if values.get("runnerGroup") != "default":
    failures.append("runnerGroup should be 'default' for a user-owned repository")
if not (0 <= values.get("minRunners", -1) <= values.get("maxRunners", -1)):
    failures.append("minRunners/maxRunners invalid")
if "containerMode" in values:
    failures.append("containerMode must be omitted when template.spec is customized")

spec = values["template"]["spec"]
all_containers = list(spec.get("initContainers", [])) + list(spec.get("containers", []))
names = [c["name"] for c in all_containers]
if len(names) != len(set(names)):
    failures.append("duplicate container names")
for c in all_containers:
    if "limits" not in c.get("resources", {}):
        failures.append(f"container {c['name']} has no resource limits")
    if "latest" in str(c.get("image", "")):
        warnings.append(f"container {c['name']} uses mutable :latest tag (pin by digest before prod)")
    sc = c.get("securityContext", {})
    if c["name"] == "runner" and sc.get("privileged") is not False:
        failures.append("runner container must set privileged: false")
    if c["name"] == "dind" and sc.get("privileged") is not True:
        failures.append("rootless dind container requires privileged: true")
for v in spec.get("volumes", []):
    if "emptyDir" not in v or "sizeLimit" not in v["emptyDir"]:
        failures.append(f"volume {v['name']} lacks an emptyDir.sizeLimit")

routing = (arc / "workflows" / "erp-arc-routing.fragment.yml").read_text()
if "vars.ERP_ARC_RUNNER" not in routing or "github.event.pull_request.head.repo.full_name" not in routing:
    failures.append("workflow routing fragment missing fork-PR guard or ERP_ARC_RUNNER toggle")

for msg in warnings:
    print(f"WARN: {msg}")
for msg in failures:
    print(f"FAIL: {msg}", file=sys.stderr)
sys.exit(1 if failures else 0)
PY

if command -v helm >/dev/null 2>&1; then
  ok "helm available (run scripts/install.sh with ARC_DRY_RUN=1 for chart render)"
else
  warn "helm not installed locally — chart rendering is validated on the cluster host by scripts/install.sh ARC_DRY_RUN=1"
fi

if [ "$FAILED" -ne 0 ]; then
  echo "ARC configuration validation FAILED" >&2
  exit 1
fi
echo "ARC configuration validation PASSED"
