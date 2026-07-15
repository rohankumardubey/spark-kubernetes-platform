#!/usr/bin/env bash

set -Eeuo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=scripts/lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"

ensure_local_dirs

step=0
total_steps=8
run_step() {
    local name=$1
    shift
    step=$((step + 1))
    log "Demo ${step}/${total_steps}: ${name}"
    "$@"
}

full_platform_present() {
    kube -n data-platform get statefulset kafka seaweedfs >/dev/null 2>&1 &&
        [[ -n $(kube -n airflow get service -l component=api-server -o name 2>/dev/null) ]] &&
        kube -n monitoring get service spark-history-server >/dev/null 2>&1 &&
        kube get queue spark-standard >/dev/null 2>&1
}

validate_demo_services() {
    "${SCRIPT_DIR}/validate-cluster.sh"
    "${SCRIPT_DIR}/validate-operator.sh"
    kube -n data-platform rollout status statefulset/kafka --timeout=2m
    kube -n data-platform rollout status statefulset/seaweedfs --timeout=2m
    "${SCRIPT_DIR}/validate-storage.sh"
    "${SCRIPT_DIR}/validate-monitoring.sh" full
    "${SCRIPT_DIR}/validate-volcano.sh"
    kube -n airflow wait pod -l component=scheduler --for=condition=Ready --timeout=2m
    "${SCRIPT_DIR}/validate-spark-connect.sh"
}

run_batch_demo() {
    "${SCRIPT_DIR}/deploy-batch.sh" full
    "${ROOT_DIR}/tests/integration/test-batch.sh"
}

if context_exists || kind_cluster_exists; then
    assert_local_context
fi

if ! context_exists || ! kind_cluster_exists || ! full_platform_present; then
    log "A complete full-profile platform is not present; running the idempotent full installer"
    "${SCRIPT_DIR}/install-all.sh" full
fi

assert_local_context
if ! kube -n spark-streaming get sparkapplication kafka-iceberg-stream >/dev/null 2>&1; then
    log "Restarting the stopped streaming workload"
    "${SCRIPT_DIR}/deploy-streaming.sh" full
fi
if ! kube -n spark-interactive get sparkconnect spark-connect >/dev/null 2>&1; then
    log "Restarting the stopped Spark Connect workload"
    "${SCRIPT_DIR}/install-spark-connect.sh"
fi

run_step "validate full-profile services" validate_demo_services
run_step "submit and validate the deterministic batch job" run_batch_demo
run_step "produce Kafka demonstration events" env DATASET=all "${SCRIPT_DIR}/run-producer.sh"
run_step "query the Iceberg table with a finite Spark job" "${SCRIPT_DIR}/run-iceberg-query.sh"
run_step "query Iceberg through Spark Connect" "${SCRIPT_DIR}/run-spark-connect-client.sh"
run_step "trigger and validate the Airflow Spark DAG" "${SCRIPT_DIR}/test-airflow.sh"
run_step "demonstrate Volcano gang admission" "${SCRIPT_DIR}/test-volcano-scheduling.sh"
run_step "start localhost UI and API forwards" "${SCRIPT_DIR}/port-forward.sh" full

log "Full demonstration passed"
log "Airflow http://127.0.0.1:8080; Grafana http://127.0.0.1:3000"
log "Prometheus http://127.0.0.1:9090; History Server http://127.0.0.1:18080"
log "Run 'make stop-all' to stop project workloads and forwards while preserving platform data"
