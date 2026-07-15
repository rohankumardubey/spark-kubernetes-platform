#!/usr/bin/env bash

set -Eeuo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
"${SCRIPT_DIR}/run-spark-tool.sh" \
    iceberg-query \
    iceberg-query \
    local:///opt/spark/app/query_iceberg.py \
    ICEBERG_QUERY_COUNT=
