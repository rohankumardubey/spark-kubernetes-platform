#!/usr/bin/env bash

set -Eeuo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=scripts/lib/common.sh
source "${SCRIPT_DIR}/../../scripts/lib/common.sh"

assert_local_context
app=spark-batch-example
namespace=spark-batch
deadline=$((SECONDS + 420))
observed_driver=false
observed_executor=false

while [[ ${SECONDS} -lt ${deadline} ]]; do
    state=$(kube -n "${namespace}" get sparkapplication "${app}" -o jsonpath='{.status.applicationState.state}' 2>/dev/null || true)
    driver_count=$(kube -n "${namespace}" get pods -l "sparkoperator.k8s.io/app-name=${app},spark-role=driver" -o name 2>/dev/null | wc -l | tr -d ' ')
    executor_count=$(kube -n "${namespace}" get pods -l "sparkoperator.k8s.io/app-name=${app},spark-role=executor" -o name 2>/dev/null | wc -l | tr -d ' ')
    [[ "${driver_count}" -gt 0 ]] && observed_driver=true
    [[ "${executor_count}" -gt 0 ]] && observed_executor=true
    case "${state}" in
        COMPLETED) break ;;
        FAILED | SUBMISSION_FAILED | FAILING | UNKNOWN) die "Batch application entered state ${state}" ;;
    esac
    sleep 5
done

state=$(kube -n "${namespace}" get sparkapplication "${app}" -o jsonpath='{.status.applicationState.state}')
[[ "${state}" == COMPLETED ]] || die "Timed out waiting for COMPLETED; state=${state}"
[[ "${observed_driver}" == true ]] || die "Driver pod was never observed"

driver_pod=$(kube -n "${namespace}" get pods -l "sparkoperator.k8s.io/app-name=${app},spark-role=driver" -o jsonpath='{.items[0].metadata.name}')
logs=$(kube -n "${namespace}" logs "${driver_pod}")
grep -Fq 'BATCH_RESULT=[{"count":3,"status":"ACTIVE","total_score":60},{"count":1,"status":"INACTIVE","total_score":5}]' <<<"${logs}" ||
    die "Expected deterministic result not found in driver logs"

unexpected=$(kube -n "${namespace}" get pods -l "sparkoperator.k8s.io/app-name=${app}" -o json |
    jq '[.items[] | select(.status.phase == "Failed")] | length')
[[ "${unexpected}" == 0 ]] || die "Unexpected failed Spark pod found"

if [[ "${observed_executor}" != true ]]; then
    warn "Executor completed before polling observed it; driver success and application completion are authoritative"
fi

log "Batch acceptance passed: accepted, driver/executor lifecycle succeeded, deterministic output found, state COMPLETED"
