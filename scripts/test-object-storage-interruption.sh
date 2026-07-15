#!/usr/bin/env bash

set -Eeuo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=scripts/lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"

assert_local_context
ensure_local_dirs
restored=false

restore_storage() {
    if [[ "${restored}" != true ]]; then
        kube -n data-platform scale statefulset seaweedfs --replicas=1 >/dev/null 2>&1 || true
        kube -n data-platform rollout status statefulset seaweedfs --timeout=180s >/dev/null 2>&1 || true
    fi
}
trap restore_storage EXIT

driver=$(kube -n spark-streaming get pod \
    -l 'sparkoperator.k8s.io/app-name=kafka-iceberg-stream,spark-role=driver' \
    -o jsonpath='{.items[0].metadata.name}')
progress_before=$(kube -n spark-streaming logs "${driver}" 2>/dev/null | grep -c '"stream_batch_progress"' || true)
kube -n data-platform scale statefulset seaweedfs --replicas=0
kube -n data-platform wait pod -l app.kubernetes.io/name=seaweedfs --for=delete --timeout=120s
DATASET=invalid "${SCRIPT_DIR}/run-producer.sh"

deadline=$((SECONDS + 180))
failure=""
while ((SECONDS < deadline)); do
    failure=$(kube -n spark-streaming logs "${driver}" 2>/dev/null | grep '"event":"stream_batch_failure"' | tail -1 || true)
    [[ -n "${failure}" ]] && break
    sleep 5
done
[[ -n "${failure}" ]] || die "No storage-related micro-batch failure was observed"
printf '%s\n' "${failure}" >"${ROOT_DIR}/.local/results/object-storage-interruption.log"

kube -n data-platform scale statefulset seaweedfs --replicas=1
kube -n data-platform rollout status statefulset seaweedfs --timeout=180s
restored=true
trap - EXIT

"${SCRIPT_DIR}/deploy-streaming.sh" standard
deadline=$((SECONDS + 360))
while ((SECONDS < deadline)); do
    new_driver=$(kube -n spark-streaming get pod \
        -l 'sparkoperator.k8s.io/app-name=kafka-iceberg-stream,spark-role=driver' \
        -o jsonpath='{.items[0].metadata.name}' 2>/dev/null || true)
    if [[ -n "${new_driver}" ]]; then
        progress_after=$(kube -n spark-streaming logs "${new_driver}" 2>/dev/null | grep -c '"stream_batch_progress"' || true)
        if [[ "${new_driver}" != "${driver}" && "${progress_after}" -gt 0 ]] || [[ "${progress_after}" -gt "${progress_before}" ]]; then
            break
        fi
    fi
    sleep 5
done
[[ -n "${new_driver:-}" ]] || die "Streaming application did not recover after object storage restoration"
[[ "${progress_after:-0}" -gt 0 ]] || die "No successful micro-batch was observed after storage restoration"
"${SCRIPT_DIR}/validate-storage.sh"
log "Object-storage interruption exercise passed; storage and streaming were restored"
