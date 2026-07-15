#!/usr/bin/env bash

set -Eeuo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=scripts/lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"

assert_local_context
ensure_local_dirs
selector='sparkoperator.k8s.io/app-name=kafka-iceberg-stream,spark-role=driver'
driver=$(kube -n spark-streaming get pod -l "${selector}" -o jsonpath='{.items[0].metadata.name}')
uid=$(kube -n spark-streaming get pod "${driver}" -o jsonpath='{.metadata.uid}')
kube -n spark-streaming logs "${driver}" >"${ROOT_DIR}/.local/results/driver-before-delete.log" 2>&1 || true
kube -n spark-streaming delete pod "${driver}" --wait=false

deadline=$((SECONDS + 360))
replacement=""
while ((SECONDS < deadline)); do
    replacement=$(kube -n spark-streaming get pod -l "${selector}" \
        -o jsonpath="{.items[?(@.metadata.uid!='${uid}')].metadata.name}" 2>/dev/null || true)
    if [[ -n "${replacement}" ]] && kube -n spark-streaming logs "${replacement}" 2>/dev/null | grep -q '"event":"stream_starting"'; then
        break
    fi
    sleep 5
done
[[ -n "${replacement}" ]] || die "Operator restartPolicy=Always did not replace the streaming driver"
kube -n spark-streaming get sparkapplication kafka-iceberg-stream -o yaml \
    >"${ROOT_DIR}/.local/results/driver-failure-sparkapplication.yaml"
log "Driver failure exercise passed: the operator replaced ${driver} with ${replacement}"
