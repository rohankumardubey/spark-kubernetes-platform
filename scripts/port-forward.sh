#!/usr/bin/env bash

set -Eeuo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=scripts/lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"

profile=${1:-standard}
validate_profile "${profile}"
assert_local_context
ensure_local_dirs
"${SCRIPT_DIR}/stop-port-forward.sh"

start_forward() {
    local name=$1
    local namespace=$2
    local resource=$3
    local mapping=$4
    if ! kube -n "${namespace}" get "${resource}" >/dev/null 2>&1; then
        warn "Skipping ${name}; ${namespace}/${resource} is not installed"
        return
    fi
    kube -n "${namespace}" port-forward --address 127.0.0.1 "${resource}" "${mapping}" \
        >"${ROOT_DIR}/.local/logs/${name}-port-forward.log" 2>&1 &
    printf '%s\n' "$!" >"${ROOT_DIR}/.local/run/${name}.pid"
}

if profile_at_least "${profile}" standard; then
    start_forward history-server monitoring service/spark-history-server 18080:18080
    prometheus_service=$(kube -n monitoring get service \
        -l app=kube-prometheus-stack-prometheus -o name 2>/dev/null | head -1 || true)
    [[ -z "${prometheus_service}" ]] || start_forward prometheus monitoring "${prometheus_service}" 9090:9090
fi

if [[ "${profile}" == full ]]; then
    grafana_service=$(kube -n monitoring get service \
        -l app.kubernetes.io/name=grafana -o name 2>/dev/null | head -1 || true)
    [[ -z "${grafana_service}" ]] || start_forward grafana monitoring "${grafana_service}" 3000:80
    start_forward spark-connect spark-interactive service/spark-connect 15002:15002
    airflow_service=$(kube -n airflow get service \
        -l component=api-server -o name 2>/dev/null | head -1 || true)
    [[ -z "${airflow_service}" ]] || start_forward airflow airflow "${airflow_service}" 8080:8080
fi

sleep 2
log "Local forwards started on 127.0.0.1 only; inspect .local/logs/*-port-forward.log"
profile_at_least "${profile}" standard && log "History Server http://127.0.0.1:18080; Prometheus http://127.0.0.1:9090"
[[ "${profile}" != full ]] || log "Grafana http://127.0.0.1:3000; Airflow http://127.0.0.1:8080; Spark Connect sc://127.0.0.1:15002"
