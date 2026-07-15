#!/usr/bin/env bash

set -Eeuo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=scripts/lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"

profile=${1:-minimal}
validate_profile "${profile}"
ensure_local_dirs

run_phase() {
    local name=$1
    shift
    log "Starting phase: ${name}"
    "$@" 2>&1 | tee "${ROOT_DIR}/.local/logs/install-${profile}-${name}.log"
    log "Passed phase: ${name}"
}

run_phase prerequisites "${SCRIPT_DIR}/check-prerequisites.sh" "${profile}"
run_phase cluster "${ROOT_DIR}/kind/create-cluster.sh" "${profile}"
run_phase images "${SCRIPT_DIR}/build-images.sh" "${profile}"
run_phase image-load "${SCRIPT_DIR}/load-kind-images.sh" "${profile}"
run_phase platform-base "${SCRIPT_DIR}/apply-platform-base.sh" "${profile}"
run_phase operator "${SCRIPT_DIR}/install-operator.sh" "${profile}"

if [[ "${profile}" == full ]]; then
    run_phase volcano "${SCRIPT_DIR}/install-volcano.sh"
fi

if profile_at_least "${profile}" standard; then
    # Standard/full batch applications use the S3A endpoint and credential
    # secret, so the data plane must be ready before their acceptance test.
    run_phase data-plane "${SCRIPT_DIR}/install-data-plane.sh"
    run_phase storage-validation "${SCRIPT_DIR}/validate-storage.sh"
fi

run_phase batch-deploy "${SCRIPT_DIR}/deploy-batch.sh" "${profile}"
run_phase batch-test "${ROOT_DIR}/tests/integration/test-batch.sh"

if profile_at_least "${profile}" standard; then
    run_phase monitoring "${SCRIPT_DIR}/install-monitoring.sh" "${profile}"
    run_phase streaming-deploy "${SCRIPT_DIR}/deploy-streaming.sh" "${profile}"
    run_phase streaming-test "${ROOT_DIR}/tests/integration/test-streaming.sh"
fi

if [[ "${profile}" == full ]]; then
    run_phase airflow "${SCRIPT_DIR}/install-airflow.sh"
    run_phase airflow-test "${SCRIPT_DIR}/test-airflow.sh"
    run_phase spark-connect "${SCRIPT_DIR}/install-spark-connect.sh"
fi

printf '%s\n' "${profile}" >"${ROOT_DIR}/.local/installed-profile"
log "PROFILE=${profile} installation and acceptance tests passed"
