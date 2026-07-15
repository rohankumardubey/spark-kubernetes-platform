#!/usr/bin/env bash

set -Eeuo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=scripts/lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"

assert_local_context
ensure_local_dirs
checkpoint=s3a://spark-checkpoints/customer-events/main

query_count() {
    "${ROOT_DIR}/scripts/run-iceberg-query.sh" | sed -n 's/^.*ICEBERG_QUERY_COUNT=\([0-9][0-9]*\).*$/\1/p' | tail -1
}

wait_for_progress() {
    local driver=$1
    local deadline=$((SECONDS + 300))
    local progress
    while [[ ${SECONDS} -lt ${deadline} ]]; do
        progress=$(kube -n spark-streaming logs "${driver}" 2>/dev/null | grep '"event":"stream_batch_progress"' | tail -1 || true)
        if [[ -n "${progress}" ]]; then
            printf '%s\n' "${progress}"
            return 0
        fi
        sleep 5
    done
    return 1
}

CHECKPOINT_PATH="${checkpoint}" "${ROOT_DIR}/scripts/deploy-streaming.sh" standard
DATASET=first "${ROOT_DIR}/scripts/run-producer.sh"
driver_before=$(kube -n spark-streaming get pods -l 'sparkoperator.k8s.io/app-name=kafka-iceberg-stream,spark-role=driver' -o jsonpath='{.items[0].metadata.name}')
progress_before=$(wait_for_progress "${driver_before}") || die "No pre-restart micro-batch progress observed"
count_before=$(query_count)
[[ -n "${count_before}" ]] || die "Could not query pre-restart Iceberg count"

helm --kube-context "${KUBE_CONTEXT}" uninstall kafka-iceberg-stream --namespace spark-streaming --wait
kube -n spark-streaming wait pod -l sparkoperator.k8s.io/app-name=kafka-iceberg-stream --for=delete --timeout=180s || true

CHECKPOINT_PATH="${checkpoint}" "${ROOT_DIR}/scripts/deploy-streaming.sh" standard
driver_after=$(kube -n spark-streaming get pods -l 'sparkoperator.k8s.io/app-name=kafka-iceberg-stream,spark-role=driver' -o jsonpath='{.items[0].metadata.name}')
DATASET=second "${ROOT_DIR}/scripts/run-producer.sh"
progress_after=$(wait_for_progress "${driver_after}") || die "No post-restart micro-batch progress observed"
count_after=$(query_count)
expected=$((count_before + 2))
[[ "${count_after}" -eq "${expected}" ]] || die "Expected ${expected} records after recovery, found ${count_after}"

jq -n \
    --arg checkpoint "${checkpoint}" \
    --argjson count_before "${count_before}" \
    --argjson count_after "${count_after}" \
    --argjson progress_before "${progress_before}" \
    --argjson progress_after "${progress_after}" \
    '{checkpoint:$checkpoint,count_before:$count_before,count_after:$count_after,progress_before:$progress_before,progress_after:$progress_after}' \
    >"${ROOT_DIR}/.local/results/checkpoint-recovery.json"

log "Checkpoint recovery passed: same checkpoint resumed and only two new event IDs were added"
