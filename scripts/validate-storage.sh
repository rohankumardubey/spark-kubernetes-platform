#!/usr/bin/env bash

set -Eeuo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
"${SCRIPT_DIR}/run-spark-tool.sh" \
    iceberg-validation \
    iceberg-validation \
    local:///opt/spark/app/validate_iceberg.py \
    ICEBERG_VALIDATION_COUNT=3
