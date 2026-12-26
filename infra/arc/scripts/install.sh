#!/usr/bin/env bash
# Install/upgrade ARC controller + ERP rootless-DinD runner scale set.
# Idempotent. Never accepts credentials on the command line (no shell history leak).
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
ARC_DIR="${ROOT_DIR}/infra/arc"

CONTROLLER_NS="${ARC_CONTROLLER_NS:-arc-system}"
RUNNER_NS="${ARC_RUNNER_NS:-arc-runners}"
CONTROLLER_RELEASE="${ARC_CONTROLLER_RELEASE:-arc}"
SCALE_SET_RELEASE="${ARC_SCALE_SET_RELEASE:-erp-arc}"
CHART_VERSION="${ARC_CHART_VERSION:-0.15.1}"
SECRET_NAME="${ARC_SECRET_NAME:-erp-arc-github}"
DRY_RUN="${ARC_DRY_RUN:-0}"

for cmd in helm kubectl jq; do
  command -v "$cmd" >/dev/null 2>&1 || { echo "required tool missing: $cmd" >&2; exit 1; }
done

# K8s >= 1.29 is required for native sidecar initContainers (restartPolicy: Always,
# startupProbe) used by the rootless dind container in values-erp.yaml.
server_minor="$(kubectl version -o json | jq -r '.serverVersion.minor | gsub("[^0-9]"; "")')"
server_major="$(kubectl version -o json | jq -r '.serverVersion.major | gsub("[^0-9]"; "")')"
if [ "${server_major}" -lt 1 ] || { [ "${server_major}" -eq 1 ] && [ "${server_minor}" -lt 29 ]; }; then
  echo "Kubernetes ${server_major}.${server_minor} < 1.29: remove restartPolicy/startupProbe from the dind initContainer or use containerMode.type=dind (see AUDIT-supplied-values.md)." >&2
  exit 1
fi

if [ "$DRY_RUN" != "1" ]; then
  kubectl create namespace "$RUNNER_NS" --dry-run=client -o yaml | kubectl apply -f -
  if ! kubectl get secret "$SECRET_NAME" -n "$RUNNER_NS" >/dev/null 2>&1; then
    echo "Missing secret ${SECRET_NAME} in namespace ${RUNNER_NS}. Create it first (GitHub App preferred):" >&2
    echo "  kubectl create secret generic ${SECRET_NAME} -n ${RUNNER_NS} \\" >&2
    echo "    --from-literal=github_app_id='<app-id>' \\" >&2
    echo "    --from-literal=github_app_installation_id='<installation-id>' \\" >&2
    echo "    --from-file=github_app_private_key=<app-private-key.pem>" >&2
    exit 1
  fi
fi

controller_chart="oci://ghcr.io/actions/actions-runner-controller-charts/gha-runner-scale-set-controller"
scaleset_chart="oci://ghcr.io/actions/actions-runner-controller-charts/gha-runner-scale-set"

if [ "$DRY_RUN" = "1" ]; then
  helm template "$CONTROLLER_RELEASE" "$controller_chart" --version "$CHART_VERSION" \
    -f "${ARC_DIR}/controller-values.yaml" >/dev/null
  helm template "$SCALE_SET_RELEASE" "$scaleset_chart" --version "$CHART_VERSION" \
    -f "${ARC_DIR}/values-erp.yaml" >/dev/null
  echo "DRY_RUN=1: both charts rendered successfully."
else
  helm upgrade --install "$CONTROLLER_RELEASE" "$controller_chart" \
    --version "$CHART_VERSION" --namespace "$CONTROLLER_NS" --create-namespace \
    --wait --timeout 5m \
    -f "${ARC_DIR}/controller-values.yaml"

  helm upgrade --install "$SCALE_SET_RELEASE" "$scaleset_chart" \
    --version "$CHART_VERSION" --namespace "$RUNNER_NS" \
    --wait --timeout 5m \
    -f "${ARC_DIR}/values-erp.yaml"

  kubectl -n "$RUNNER_NS" get autoscalingrunnerset,ephemeralrunnerset
  kubectl -n "$RUNNER_NS" get pods -l "app.kubernetes.io/name=${SCALE_SET_RELEASE}"
fi

echo
echo "Before production, pin :latest images to digests:"
echo "  crane digest ghcr.io/actions/actions-runner:latest"
echo "  crane digest docker:dind-rootless"
echo "  crane digest ghcr.io/nyeinpyaesone-ui/erp-arc-runner:latest"
