#!/usr/bin/env bash

set -Eeuo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=scripts/lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"

assert_local_context
for crd in podgroups.scheduling.volcano.sh queues.scheduling.volcano.sh jobs.batch.volcano.sh; do
    kube get crd "${crd}" >/dev/null
done
while IFS= read -r deployment; do
    kube -n volcano-system rollout status "deployment/${deployment}" --timeout=5m
done < <(kube -n volcano-system get deployment -o jsonpath='{range .items[*]}{.metadata.name}{"\n"}{end}')

for queue in spark-critical spark-standard spark-interactive; do
    kube get queue "${queue}" >/dev/null
done
kube -n volcano-system get pods -o wide
kube get queues
log "Volcano scheduler, controller, admission, CRDs, and Spark queues are ready"
