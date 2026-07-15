#!/usr/bin/env bash

set -Eeuo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=scripts/lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"

assert_local_context
log "Context: ${KUBE_CONTEXT}; API: loopback only"
kube get nodes -o wide
kube get namespaces -l app.kubernetes.io/part-of=spark-local
kube get sparkapplications --all-namespaces 2>/dev/null || true
kube get sparkconnects --all-namespaces 2>/dev/null || true
kube get pods --all-namespaces -l app.kubernetes.io/part-of=spark-local -o wide
kube get resourcequota,limitrange --all-namespaces 2>/dev/null || true
kube get queues.scheduling.volcano.sh 2>/dev/null || true
log "Secret objects and values are intentionally omitted"
