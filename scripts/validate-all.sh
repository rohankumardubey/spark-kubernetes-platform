#!/usr/bin/env bash

set -Eeuo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=scripts/lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"

profile=${1:-minimal}
validate_profile "${profile}"
assert_local_context

"${SCRIPT_DIR}/validate-cluster.sh"
"${SCRIPT_DIR}/validate-operator.sh"
"${ROOT_DIR}/tests/integration/test-batch.sh"

if profile_at_least "${profile}" standard; then
    kube -n data-platform rollout status statefulset/kafka --timeout=2m
    kube -n data-platform rollout status statefulset/seaweedfs --timeout=2m
    "${SCRIPT_DIR}/validate-storage.sh"
    "${SCRIPT_DIR}/validate-monitoring.sh" "${profile}"
    "${ROOT_DIR}/tests/integration/test-streaming.sh"
fi

if [[ "${profile}" == full ]]; then
    "${SCRIPT_DIR}/validate-volcano.sh"
    kube -n airflow wait pod -l component=scheduler --for=condition=Ready --timeout=2m
    kube -n airflow get pods
    "${SCRIPT_DIR}/validate-spark-connect.sh"
fi

log "All deployed validations passed for PROFILE=${profile}"
