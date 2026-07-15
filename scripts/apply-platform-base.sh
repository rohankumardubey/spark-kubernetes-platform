#!/usr/bin/env bash

set -Eeuo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=scripts/lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"

profile=${1:-minimal}
validate_profile "${profile}"
assert_local_context

kube apply -f "${ROOT_DIR}/platform/namespaces/minimal.yaml"
kube apply -f "${ROOT_DIR}/platform/rbac/spark-batch.yaml"
kube apply -f "${ROOT_DIR}/platform/quotas/spark-batch.yaml"

if profile_at_least "${profile}" standard; then
    kube apply -f "${ROOT_DIR}/platform/namespaces/standard.yaml"
    kube apply -f "${ROOT_DIR}/platform/rbac/spark-streaming.yaml"
    kube apply -f "${ROOT_DIR}/platform/quotas/spark-streaming.yaml"
fi

if profile_at_least "${profile}" full; then
    kube apply -f "${ROOT_DIR}/platform/namespaces/full.yaml"
    kube apply -f "${ROOT_DIR}/platform/rbac/spark-interactive.yaml"
    kube apply -f "${ROOT_DIR}/platform/quotas/spark-interactive.yaml"
fi

log "Namespaces, RBAC, quotas, and limits applied for PROFILE=${profile}"
