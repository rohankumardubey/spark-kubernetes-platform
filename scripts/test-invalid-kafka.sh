#!/usr/bin/env bash

set -Eeuo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=scripts/lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"

assert_local_context
driver=$(kube -n spark-streaming get pods \
    -l 'sparkoperator.k8s.io/app-name=kafka-iceberg-stream,spark-role=driver' \
    -o jsonpath='{.items[0].metadata.name}')
before=$(kube -n spark-streaming logs "${driver}" | grep -c '"stream_batch_progress"' || true)
DATASET=invalid "${SCRIPT_DIR}/run-producer.sh"

deadline=$((SECONDS + 300))
while ((SECONDS < deadline)); do
    logs=$(kube -n spark-streaming logs "${driver}" 2>/dev/null || true)
    progress_count=$(grep -c '"stream_batch_progress"' <<<"${logs}" || true)
    if [[ "${progress_count}" -gt "${before}" ]] && grep -q '"invalid_records":2' <<<"${logs}"; then
        break
    fi
    sleep 5
done
grep -q '"invalid_records":2' <<<"${logs:-}" || die "Streaming logs did not report two invalid records"
"${SCRIPT_DIR}/inspect-s3-prefix.sh" dead-letter customer-events 1
log "Invalid Kafka exercise passed: malformed records were reported and written to the dead-letter prefix"
