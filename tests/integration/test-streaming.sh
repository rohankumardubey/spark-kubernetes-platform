#!/usr/bin/env bash

set -Eeuo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=scripts/lib/common.sh
source "${SCRIPT_DIR}/../../scripts/lib/common.sh"

assert_local_context
app=kafka-iceberg-stream
namespace=spark-streaming

deadline=$((SECONDS + 300))
while [[ ${SECONDS} -lt ${deadline} ]]; do
    driver=$(kube -n "${namespace}" get pods -l "sparkoperator.k8s.io/app-name=${app},spark-role=driver" -o jsonpath='{.items[0].metadata.name}' 2>/dev/null || true)
    if [[ -n "${driver}" ]] && kube -n "${namespace}" logs "${driver}" 2>/dev/null | grep -q '"event":"stream_starting"'; then
        break
    fi
    sleep 5
done
[[ -n "${driver:-}" ]] || die "Streaming driver did not start"

DATASET=first "${ROOT_DIR}/scripts/run-producer.sh"

deadline=$((SECONDS + 300))
while [[ ${SECONDS} -lt ${deadline} ]]; do
    logs=$(kube -n "${namespace}" logs "${driver}" 2>/dev/null || true)
    if grep -q '"duplicate_records":1' <<<"${logs}"; then
        break
    fi
    sleep 5
done
grep -q '"duplicate_records":1' <<<"${logs}" || die "Duplicate count was not observed"

query_output=$("${ROOT_DIR}/scripts/run-iceberg-query.sh")
printf '%s\n' "${query_output}"
query_count=$(grep -Eo 'ICEBERG_QUERY_COUNT=[0-9]+' <<<"${query_output}" | tail -1 | cut -d= -f2)
[[ "${query_count:-0}" -ge 2 ]] || die "Iceberg query contained fewer than two rows"
grep -q "evt-0001" <<<"${query_output}" || die "Iceberg query did not contain evt-0001"
grep -q "evt-0002" <<<"${query_output}" || die "Iceberg query did not contain evt-0002"
grep -q 'source_offset' <<<"${query_output}" || die "Kafka source metadata was not retained"

"${ROOT_DIR}/scripts/inspect-s3-prefix.sh" dead-letter customer-events 1
"${ROOT_DIR}/scripts/inspect-s3-prefix.sh" spark-checkpoints customer-events/main 1

log "Streaming integration passed: valid rows, malformed/late DLQ, duplicate handling, metadata, and checkpoint"
