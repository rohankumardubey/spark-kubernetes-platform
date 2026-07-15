#!/usr/bin/env bash

set -Eeuo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=scripts/lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"

profile=${1:-minimal}
validate_profile "${profile}"
require_command docker
docker version >/dev/null 2>&1 || die "Docker engine is not reachable"

log "Building ${SPARK_PLATFORM_IMAGE}"
docker build \
    --file "${ROOT_DIR}/images/spark-platform/Dockerfile" \
    --tag "${SPARK_PLATFORM_IMAGE}" \
    "${ROOT_DIR}/images/spark-platform"

"${ROOT_DIR}/images/spark-platform/validate-image.sh"

log "Building ${BATCH_IMAGE}"
docker build \
    --build-arg "PLATFORM_IMAGE=${SPARK_PLATFORM_IMAGE}" \
    --file "${ROOT_DIR}/images/spark-batch/Dockerfile" \
    --tag "${BATCH_IMAGE}" \
    "${ROOT_DIR}"

if profile_at_least "${profile}" standard; then
    log "Building ${STREAMING_IMAGE}"
    docker build \
        --build-arg "PLATFORM_IMAGE=${SPARK_PLATFORM_IMAGE}" \
        --file "${ROOT_DIR}/images/spark-streaming/Dockerfile" \
        --tag "${STREAMING_IMAGE}" \
        "${ROOT_DIR}"
fi

if [[ "${profile}" == full ]]; then
    log "Building ${AIRFLOW_IMAGE}"
    docker build \
        --file "${ROOT_DIR}/images/airflow/Dockerfile" \
        --tag "${AIRFLOW_IMAGE}" \
        "${ROOT_DIR}/images/airflow"
fi

log "Image builds passed for PROFILE=${profile}"
