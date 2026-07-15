#!/usr/bin/env bash

set -Eeuo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=scripts/lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"

assert_local_context
main_checkpoint=s3a://spark-checkpoints/customer-events/main
education_checkpoint=s3a://spark-checkpoints/customer-events/education-new

restore() {
    helm --kube-context "${KUBE_CONTEXT}" uninstall kafka-iceberg-stream --namespace spark-streaming --wait >/dev/null 2>&1 || true
    CHECKPOINT_PATH="${main_checkpoint}" "${ROOT_DIR}/scripts/deploy-streaming.sh" standard >/dev/null 2>&1 || true
}
trap restore EXIT

before=$("${ROOT_DIR}/scripts/run-iceberg-query.sh" | sed -n 's/^.*ICEBERG_QUERY_COUNT=\([0-9][0-9]*\).*$/\1/p' | tail -1)
helm --kube-context "${KUBE_CONTEXT}" uninstall kafka-iceberg-stream --namespace spark-streaming --wait
CHECKPOINT_PATH="${education_checkpoint}" "${ROOT_DIR}/scripts/deploy-streaming.sh" standard
driver=$(kube -n spark-streaming get pods -l 'sparkoperator.k8s.io/app-name=kafka-iceberg-stream,spark-role=driver' -o jsonpath='{.items[0].metadata.name}')

deadline=$((SECONDS + 300))
while [[ ${SECONDS} -lt ${deadline} ]]; do
    progress=$(kube -n spark-streaming logs "${driver}" 2>/dev/null | grep '"event":"stream_batch_progress"' | tail -1 || true)
    [[ -n "${progress}" ]] && break
    sleep 5
done
[[ -n "${progress:-}" ]] || die "New-checkpoint query did not process a micro-batch"
input=$(jq -r '.input_records' <<<"${progress}")
[[ "${input}" -gt 0 ]] || die "New checkpoint did not demonstrate offset re-evaluation"

after=$("${ROOT_DIR}/scripts/run-iceberg-query.sh" | sed -n 's/^.*ICEBERG_QUERY_COUNT=\([0-9][0-9]*\).*$/\1/p' | tail -1)
[[ "${after}" -eq "${before}" ]] || die "Idempotent Iceberg MERGE did not protect table during educational replay"

log "New checkpoint exercise passed: historical offsets were reconsidered while the idempotent table count remained ${after}"
