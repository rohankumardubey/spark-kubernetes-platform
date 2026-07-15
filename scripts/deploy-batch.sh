#!/usr/bin/env bash

set -Eeuo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=scripts/lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"

profile=${1:-minimal}
validate_profile "${profile}"
assert_local_context

chart="${ROOT_DIR}/applications/batch-example/chart"
values_args=(-f "${chart}/values.yaml" -f "${chart}/values-${profile}.yaml")
if [[ "${profile}" == full ]]; then
    values_args=(-f "${chart}/values.yaml" -f "${chart}/values-standard.yaml" -f "${chart}/values-full.yaml")
fi

kube -n spark-batch delete sparkapplication spark-batch-example --ignore-not-found --wait=true
helm --kube-context "${KUBE_CONTEXT}" upgrade --install spark-batch-example "${chart}" \
    --namespace spark-batch \
    "${values_args[@]}" \
    --wait \
    --timeout 2m

log "Batch SparkApplication submitted"
