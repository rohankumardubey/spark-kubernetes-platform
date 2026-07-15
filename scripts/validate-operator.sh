#!/usr/bin/env bash

set -Eeuo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=scripts/lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"

assert_local_context

for crd in sparkapplications.sparkoperator.k8s.io scheduledsparkapplications.sparkoperator.k8s.io sparkconnects.sparkoperator.k8s.io; do
    kube get crd "${crd}" >/dev/null
done

while IFS= read -r deployment; do
    kube -n spark-operator rollout status "deployment/${deployment}" --timeout=180s
done < <(kube -n spark-operator get deployment -l app.kubernetes.io/instance=spark-operator -o jsonpath='{range .items[*]}{.metadata.name}{"\n"}{end}')

webhook_service=$(kube -n spark-operator get service \
    -l 'app.kubernetes.io/instance=spark-operator,app.kubernetes.io/component=webhook' \
    -o jsonpath='{.items[0].metadata.name}')
[[ -n "${webhook_service}" ]] || die "Spark Operator webhook service not found"
endpoints=$(kube -n spark-operator get endpointslices.discovery.k8s.io \
    -l "kubernetes.io/service-name=${webhook_service}" \
    -o jsonpath='{.items[*].endpoints[?(@.conditions.ready==true)].addresses[*]}')
[[ -n "${endpoints}" ]] || die "Spark Operator webhook has no ready endpoint"

kube -n spark-operator get pods -o wide
log "Spark Operator controller, webhook, metrics, SparkApplication v1beta2, and SparkConnect v1alpha1 CRDs are ready"
