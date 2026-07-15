#!/usr/bin/env bash

set -Eeuo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=scripts/lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"

assert_local_context
ensure_local_dirs
app=volcano-gang-demo
podgroup="spark-${app}-pg"
queue_backup="${ROOT_DIR}/.local/results/spark-standard-queue-before.yaml"
quota_backup="${ROOT_DIR}/.local/results/spark-batch-quota-before.yaml"
kube get queue spark-standard -o yaml >"${queue_backup}"
kube -n spark-batch get resourcequota spark-batch-budget -o yaml >"${quota_backup}"

cleanup() {
    helm --kube-context "${KUBE_CONTEXT}" uninstall volcano-gang-demo --namespace spark-batch --wait >/dev/null 2>&1 || true
    kube apply -f "${ROOT_DIR}/platform/volcano/queues.yaml" >/dev/null 2>&1 || true
    kube -n spark-batch patch resourcequota spark-batch-budget --type=merge \
        -p '{"spec":{"hard":{"requests.cpu":"2","requests.memory":"3Gi","limits.cpu":"4","limits.memory":"5Gi"}}}' >/dev/null 2>&1 || true
}
trap cleanup EXIT

kube patch queue spark-standard --type=merge -p '{"spec":{"capability":{"cpu":"2","memory":"8Gi"}}}'
kube -n spark-batch patch resourcequota spark-batch-budget --type=merge \
    -p '{"spec":{"hard":{"requests.cpu":"4","requests.memory":"5Gi","limits.cpu":"6","limits.memory":"8Gi"}}}'

chart="${ROOT_DIR}/applications/batch-example/chart"
helm --kube-context "${KUBE_CONTEXT}" upgrade --install volcano-gang-demo "${chart}" \
    --namespace spark-batch \
    -f "${chart}/values.yaml" \
    -f "${chart}/values-full.yaml" \
    --set-string nameOverride=volcano-gang-demo \
    --set-string driver.coreRequest=1500m \
    --set-string driver.coreLimit=2 \
    --set-string executor.coreRequest=1500m \
    --set-string executor.coreLimit=2 \
    --set-string scheduler.minimumResources.cpu=3 \
    --set-string scheduler.minimumResources.memory=1280Mi \
    --wait \
    --timeout 2m

deadline=$((SECONDS + 180))
while [[ ${SECONDS} -lt ${deadline} ]]; do
    kube -n spark-batch get podgroup "${podgroup}" >/dev/null 2>&1 && break
    sleep 3
done
if ! kube -n spark-batch get podgroup "${podgroup}" >/dev/null 2>&1; then
    die "Volcano PodGroup ${podgroup} was not created"
fi
running=$(kube -n spark-batch get pods -l sparkoperator.k8s.io/app-name=volcano-gang-demo -o json | jq '[.items[] | select(.status.phase == "Running")] | length')
[[ "${running}" == 0 ]] || die "Gang started despite queue capacity below explicit minimum"

kube patch queue spark-standard --type=merge -p '{"spec":{"capability":{"cpu":"4","memory":"8Gi"}}}'
deadline=$((SECONDS + 420))
while [[ ${SECONDS} -lt ${deadline} ]]; do
    state=$(kube -n spark-batch get sparkapplication volcano-gang-demo -o jsonpath='{.status.applicationState.state}' 2>/dev/null || true)
    [[ "${state}" == COMPLETED ]] && break
    case "${state}" in
        FAILED | SUBMISSION_FAILED | FAILING) die "Gang demo failed with state ${state}" ;;
    esac
    sleep 5
done
[[ "${state}" == COMPLETED ]] || die "Gang demo did not complete after capacity was made available"
log "Volcano gang admission passed: PodGroup waited below minimum and completed after queue capacity increased"
