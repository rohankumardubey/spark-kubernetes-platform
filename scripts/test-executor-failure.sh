#!/usr/bin/env bash

set -Eeuo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=scripts/lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"

assert_local_context
ensure_local_dirs
selector='sparkoperator.k8s.io/app-name=kafka-iceberg-stream,spark-role=executor'
executor=$(kube -n spark-streaming get pod -l "${selector}" -o jsonpath='{.items[0].metadata.name}')
uid=$(kube -n spark-streaming get pod "${executor}" -o jsonpath='{.metadata.uid}')
kube -n spark-streaming logs "${executor}" >"${ROOT_DIR}/.local/results/executor-before-delete.log" 2>&1 || true
kube -n spark-streaming delete pod "${executor}" --wait=false

deadline=$((SECONDS + 240))
replacement=""
while ((SECONDS < deadline)); do
    replacement=$(kube -n spark-streaming get pod -l "${selector}" \
        -o jsonpath="{.items[?(@.metadata.uid!='${uid}')].metadata.name}" 2>/dev/null || true)
    if [[ -n "${replacement}" ]] && kube -n spark-streaming wait pod "${replacement}" --for=condition=Ready --timeout=5s >/dev/null 2>&1; then
        break
    fi
    sleep 3
done
[[ -n "${replacement}" ]] || die "Spark did not request a replacement executor"
kube -n spark-streaming get sparkapplication kafka-iceberg-stream -o yaml \
    >"${ROOT_DIR}/.local/results/executor-failure-sparkapplication.yaml"
log "Executor failure exercise passed: ${executor} was replaced by ${replacement}"
