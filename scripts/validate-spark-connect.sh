#!/usr/bin/env bash

set -Eeuo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=scripts/lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"

assert_local_context
timeout_seconds=${TIMEOUT_SECONDS:-300}
deadline=$((SECONDS + timeout_seconds))

while true; do
    state=$(kube -n spark-interactive get sparkconnect spark-connect \
        -o jsonpath='{.status.state}' 2>/dev/null || true)
    [[ "${state}" == "Ready" || "${state}" == "RUNNING" ]] && break
    if ((SECONDS >= deadline)); then
        kube -n spark-interactive get sparkconnect spark-connect -o yaml || true
        kube -n spark-interactive get pods,services -l app.kubernetes.io/name=spark-connect -o wide || true
        die "Spark Connect did not reach RUNNING within ${timeout_seconds}s"
    fi
    sleep 5
done

kube -n spark-interactive get service spark-connect -o jsonpath='{.spec.type}' | grep -Fxq ClusterIP ||
    die "Spark Connect service is not internal ClusterIP"
kube -n spark-interactive wait --for=condition=Ready pod \
    -l app.kubernetes.io/name=spark-connect --timeout=120s
log "Spark Connect server and internal service are ready"
