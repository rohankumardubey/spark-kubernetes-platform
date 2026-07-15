#!/usr/bin/env bash

set -Eeuo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=scripts/lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"

profile=${1:-minimal}
validate_profile "${profile}"
assert_local_context

"${ROOT_DIR}/tests/integration/test-batch.sh"
if profile_at_least "${profile}" standard; then
    "${ROOT_DIR}/tests/integration/test-streaming.sh"
fi
if [[ "${profile}" == full ]]; then
    "${ROOT_DIR}/scripts/test-volcano-scheduling.sh"
fi

log "Integration tests passed for PROFILE=${profile}"
