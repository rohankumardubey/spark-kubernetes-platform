#!/usr/bin/env bash

set -Eeuo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=scripts/lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"

require_command docker
require_command kind
if kind_cluster_exists; then
    assert_local_context
    "${SCRIPT_DIR}/stop-port-forward.sh" || true
    kind delete cluster --name "${CLUSTER_NAME}"
elif context_exists; then
    server=$("${KUBECTL}" config view --raw -o "jsonpath={.clusters[?(@.name==\"${KUBE_CONTEXT}\")].cluster.server}" 2>/dev/null || true)
    [[ "${server}" == https://127.0.0.1:* || "${server}" == https://localhost:* ]] ||
        die "Refusing to remove stale context with non-loopback API server: ${server:-unknown}"
    warn "Removing stale ${KUBE_CONTEXT} kubeconfig entries; no matching kind cluster exists"
    kind delete cluster --name "${CLUSTER_NAME}"
else
    log "kind cluster ${CLUSTER_NAME} does not exist"
fi

project_images=(
    "${AIRFLOW_IMAGE}"
    "${STREAMING_IMAGE}"
    "${BATCH_IMAGE}"
    "${SPARK_PLATFORM_IMAGE}"
    local/spark-airflow:3.2.2-r5
    local/spark-airflow:3.2.2-r4
    local/spark-airflow:3.2.2-r3
    local/spark-airflow:3.2.2-r2
    local/kafka-iceberg-stream:1.0.2
    local/spark-airflow:3.2.2-r1
    local/kafka-iceberg-stream:1.0.1
    local/spark-batch-example:1.0.1
    local/spark-platform:3.5.8-py3.10-r2
    local/kafka-iceberg-stream:1.0.0
    local/spark-batch-example:1.0.0
    local/spark-platform:3.5.8-py3.10-r1
)
for project_image in "${project_images[@]}"; do
    if docker image inspect "${project_image}" >/dev/null 2>&1; then
        docker image rm "${project_image}"
    fi
done
log "Deleted only ${CLUSTER_NAME} and immutable local/spark project images; local credentials and results remain ignored on disk"
