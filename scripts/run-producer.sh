#!/usr/bin/env bash

set -Eeuo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=scripts/lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"

assert_local_context
require_command python3

dataset=${DATASET:-all}
log_file="${ROOT_DIR}/.local/logs/kafka-producer-port-forward.log"
ensure_local_dirs
kube -n data-platform port-forward --address 127.0.0.1 service/kafka 9094:9094 >"${log_file}" 2>&1 &
forward_pid=$!
cleanup() {
    kill "${forward_pid}" >/dev/null 2>&1 || true
    wait "${forward_pid}" >/dev/null 2>&1 || true
}
trap cleanup EXIT

for _ in $(seq 1 30); do
    if nc -z 127.0.0.1 9094 >/dev/null 2>&1; then
        break
    fi
    sleep 1
done
nc -z 127.0.0.1 9094 >/dev/null 2>&1 || die "Kafka port forward did not become ready"

python3 "${ROOT_DIR}/scripts/produce_events.py" \
    --bootstrap-servers 127.0.0.1:9094 \
    --topic customer-events \
    --dataset "${dataset}"
