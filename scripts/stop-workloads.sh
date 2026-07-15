#!/usr/bin/env bash

set -Eeuo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=scripts/lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"

assert_local_context
for release_namespace in \
    kafka-iceberg-stream:spark-streaming \
    iceberg-query:spark-streaming \
    iceberg-validation:spark-streaming \
    volcano-gang-demo:spark-batch \
    spark-connect:spark-interactive \
    spark-batch-example:spark-batch; do
    release=${release_namespace%%:*}
    namespace=${release_namespace##*:}
    helm --kube-context "${KUBE_CONTEXT}" uninstall "${release}" --namespace "${namespace}" --wait 2>/dev/null || true
done
log "Project Spark workloads stopped; platform services and data were preserved"
