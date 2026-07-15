#!/usr/bin/env bash

set -Eeuo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=scripts/lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"

assert_local_context
require_command uv
require_command nc
ensure_local_dirs

"${SCRIPT_DIR}/stop-port-forward.sh" spark-connect || true
kube -n spark-interactive wait pod/spark-connect-server --for=condition=Ready --timeout=2m
kube -n spark-interactive port-forward --address 127.0.0.1 pod/spark-connect-server 15002:15002 \
    >"${ROOT_DIR}/.local/logs/spark-connect-port-forward.log" 2>&1 &
pid=$!
printf '%s\n' "${pid}" >"${ROOT_DIR}/.local/run/spark-connect.pid"
trap 'kill "${pid}" 2>/dev/null || true' EXIT

for _ in {1..30}; do
    nc -z 127.0.0.1 15002 >/dev/null 2>&1 && break
    sleep 1
done
nc -z 127.0.0.1 15002 >/dev/null 2>&1 || die "Spark Connect port forward did not become ready"

SPARK_REMOTE=sc://127.0.0.1:15002 uv run --isolated \
    --with 'pyspark[connect]==3.5.8' \
    --with 'setuptools==80.10.2' \
    "${SCRIPT_DIR}/spark-connect-client.py"
