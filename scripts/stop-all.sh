#!/usr/bin/env bash

set -Eeuo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=scripts/lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"

"${SCRIPT_DIR}/stop-port-forward.sh"

if ! context_exists && ! kind_cluster_exists; then
    log "No ${CLUSTER_NAME} cluster exists; there are no Kubernetes workloads to stop"
    exit 0
fi

assert_local_context
"${SCRIPT_DIR}/stop-workloads.sh"
log "All project Spark workloads and localhost forwards are stopped"
log "Kafka, object storage, monitoring, Airflow, PVC data, and ${CLUSTER_NAME} were preserved"
