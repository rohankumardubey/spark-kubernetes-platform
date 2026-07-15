#!/usr/bin/env bash

set -Eeuo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=scripts/lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"

profile=${1:-standard}
validate_profile "${profile}"
profile_at_least "${profile}" standard || die "Streaming requires PROFILE=standard or full"
assert_local_context

checkpoint=${CHECKPOINT_PATH:-s3a://spark-checkpoints/customer-events/main}
conflicts=$(kube -n spark-streaming get sparkapplications -o json | jq --arg checkpoint "${checkpoint}" \
    '[.items[] | select(.metadata.name != "kafka-iceberg-stream") | select(.metadata.annotations["spark-local/checkpoint-path"] == $checkpoint) | select(.status.applicationState.state != "COMPLETED" and .status.applicationState.state != "FAILED")] | length')
[[ "${conflicts}" == 0 ]] || die "Another live SparkApplication already owns checkpoint ${checkpoint}"

chart="${ROOT_DIR}/applications/kafka-iceberg-stream/chart"
values_file="${chart}/values-${profile}.yaml"
kube -n spark-streaming delete sparkapplication kafka-iceberg-stream --ignore-not-found --wait=true
helm --kube-context "${KUBE_CONTEXT}" upgrade --install kafka-iceberg-stream "${chart}" \
    --namespace spark-streaming \
    -f "${chart}/values.yaml" \
    -f "${values_file}" \
    --set-string "streaming.checkpointPath=${checkpoint}" \
    --wait \
    --timeout 2m

log "Structured Streaming SparkApplication submitted with unique checkpoint ${checkpoint}"
