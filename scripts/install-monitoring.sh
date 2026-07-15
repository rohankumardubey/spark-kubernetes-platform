#!/usr/bin/env bash

set -Eeuo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=scripts/lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"

profile=${1:-standard}
validate_profile "${profile}"
profile_at_least "${profile}" standard || die "Monitoring requires PROFILE=standard or full"
assert_local_context
"${SCRIPT_DIR}/configure-helm-repositories.sh"
monitoring_images=(
    ghcr.io/jkroepke/kube-webhook-certgen:1.8.3
    quay.io/prometheus-operator/prometheus-operator:v0.91.0
    quay.io/prometheus-operator/prometheus-config-reloader:v0.91.0
    quay.io/prometheus/prometheus:v3.11.3-distroless
    registry.k8s.io/kube-state-metrics/kube-state-metrics:v2.19.0
)
if [[ "${profile}" == full ]]; then
    monitoring_images+=(docker.io/grafana/grafana:13.0.1-security-01 quay.io/kiwigrid/k8s-sidecar:2.7.3)
fi
for image in "${monitoring_images[@]}"; do
    load_docker_image_to_kind "${image}"
done

kube apply -f "${ROOT_DIR}/platform/quotas/monitoring.yaml"
"${SCRIPT_DIR}/create-local-secrets.sh"
chart="${ROOT_DIR}/platform/monitoring"
helm dependency build --skip-refresh "${chart}"
values_args=(-f "${chart}/values-standard.yaml")
if [[ "${profile}" == full ]]; then
    values_args+=(-f "${chart}/values-full.yaml")
fi

helm --kube-context "${KUBE_CONTEXT}" upgrade --install spark-monitoring "${chart}" \
    --namespace monitoring \
    "${values_args[@]}" \
    --atomic \
    --timeout 10m

kube apply -f "${ROOT_DIR}/platform/monitoring/podmonitors.yaml"
kube apply -f "${ROOT_DIR}/platform/monitoring/prometheus-rules.yaml"
kube apply -f "${ROOT_DIR}/platform/monitoring/grafana-dashboard.yaml"
kube apply -f "${ROOT_DIR}/platform/history-server/history-server.yaml"
kube -n monitoring rollout status deployment/spark-history-server --timeout=5m

"${SCRIPT_DIR}/validate-monitoring.sh" "${profile}"
