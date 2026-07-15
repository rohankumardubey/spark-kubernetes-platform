#!/usr/bin/env bash

set -Eeuo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=scripts/lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"

profile=${1:-standard}
assert_local_context
ensure_local_dirs

kube -n monitoring wait pod -l app.kubernetes.io/name=prometheus --for=condition=Ready --timeout=5m
prometheus_service=$(kube -n monitoring get service spark-monitoring-prometheus -o jsonpath='{.metadata.name}')
kube -n monitoring port-forward --address 127.0.0.1 "service/${prometheus_service}" 19090:9090 >"${ROOT_DIR}/.local/logs/prometheus-validation.log" 2>&1 &
prometheus_pid=$!
kube -n monitoring port-forward --address 127.0.0.1 service/spark-history-server 18080:18080 >"${ROOT_DIR}/.local/logs/history-validation.log" 2>&1 &
history_pid=$!
cleanup() {
    kill "${prometheus_pid}" "${history_pid}" >/dev/null 2>&1 || true
    wait "${prometheus_pid}" "${history_pid}" >/dev/null 2>&1 || true
}
trap cleanup EXIT

for _ in $(seq 1 60); do
    if curl -fsS http://127.0.0.1:19090/-/ready >/dev/null 2>&1 && curl -fsS http://127.0.0.1:18080/ >/dev/null 2>&1; then
        break
    fi
    sleep 1
done
curl -fsS http://127.0.0.1:19090/-/ready >/dev/null || die "Prometheus did not become ready"
curl -fsS http://127.0.0.1:18080/api/v1/applications >"${ROOT_DIR}/.local/results/history-applications.json"

targets=$(curl -fsS http://127.0.0.1:19090/api/v1/targets | jq '[.data.activeTargets[] | select(.health == "up")] | length')
[[ "${targets}" -gt 0 ]] || die "Prometheus has no healthy targets"

if [[ "${profile}" == full ]]; then
    kube -n monitoring wait pod -l app.kubernetes.io/name=grafana --for=condition=Ready --timeout=5m
fi

log "Prometheus targets and Spark History Server endpoint validated"
