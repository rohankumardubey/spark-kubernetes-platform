#!/usr/bin/env bash

set -Eeuo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=scripts/lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"

assert_local_context
ensure_local_dirs
quota=spark-streaming-budget
backup="${ROOT_DIR}/.local/results/${quota}-before.yaml"
kube -n spark-streaming get resourcequota "${quota}" -o yaml >"${backup}"

restore() {
    kube -n spark-streaming patch resourcequota "${quota}" --type=merge \
        -p '{"spec":{"hard":{"requests.cpu":"3","requests.memory":"5Gi","limits.cpu":"6","limits.memory":"8Gi","pods":"16","services":"8"}}}' >/dev/null 2>&1 || true
}
trap restore EXIT

current_cpu=$(kube -n spark-streaming get resourcequota "${quota}" -o jsonpath='{.status.used.requests\.cpu}')
kube -n spark-streaming patch resourcequota "${quota}" --type=merge \
    -p "{\"spec\":{\"hard\":{\"requests.cpu\":\"${current_cpu}\"}}}"
executor=$(kube -n spark-streaming get pod \
    -l 'sparkoperator.k8s.io/app-name=kafka-iceberg-stream,spark-role=executor' \
    -o jsonpath='{.items[0].metadata.name}')
kube -n spark-streaming delete pod "${executor}" --wait=true

sleep 15
events=$(kube -n spark-streaming get events --sort-by=.metadata.creationTimestamp -o json)
jq -e '[.items[] | select(.reason == "FailedCreate" or .reason == "FailedScheduling") | select(.message | test("quota|exceeded"; "i"))] | length > 0' <<<"${events}" >/dev/null ||
    die "No quota rejection event was observed"

restore
trap - EXIT
kube -n spark-streaming wait pod \
    -l 'sparkoperator.k8s.io/app-name=kafka-iceberg-stream,spark-role=executor' \
    --for=condition=Ready --timeout=180s
log "ResourceQuota exercise passed and the original conservative budget was restored"
