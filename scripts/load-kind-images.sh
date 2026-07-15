#!/usr/bin/env bash

set -Eeuo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=scripts/lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"

profile=${1:-minimal}
validate_profile "${profile}"
assert_local_context

images=("${SPARK_PLATFORM_IMAGE}" "${BATCH_IMAGE}")
if profile_at_least "${profile}" standard; then
    images+=("${STREAMING_IMAGE}")
fi
if [[ "${profile}" == full ]]; then
    images+=("${AIRFLOW_IMAGE}")
fi

for image in "${images[@]}"; do
    docker image inspect "${image}" >/dev/null 2>&1 || die "Cannot load missing image: ${image}"
    load_docker_image_to_kind "${image}"
done

log "Project images loaded into ${CLUSTER_NAME}"
