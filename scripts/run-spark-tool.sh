#!/usr/bin/env bash

set -Eeuo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=scripts/lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"

[[ $# -eq 4 ]] || die "Usage: run-spark-tool.sh <release> <app-name> <main-file> <log-marker>"
release=$1
app=$2
main_file=$3
marker=$4
assert_local_context

chart="${ROOT_DIR}/applications/kafka-iceberg-stream/chart"
kube -n spark-streaming delete sparkapplication "${app}" --ignore-not-found --wait=true
helm --kube-context "${KUBE_CONTEXT}" upgrade --install "${release}" "${chart}" \
    --namespace spark-streaming \
    -f "${chart}/values.yaml" \
    -f "${chart}/values-standard.yaml" \
    --set stream.enabled=false \
    --set tool.enabled=true \
    --set-string "tool.name=${app}" \
    --set-string "tool.mainApplicationFile=${main_file}" \
    --wait \
    --timeout 2m

deadline=$((SECONDS + 420))
while [[ ${SECONDS} -lt ${deadline} ]]; do
    state=$(kube -n spark-streaming get sparkapplication "${app}" -o jsonpath='{.status.applicationState.state}' 2>/dev/null || true)
    case "${state}" in
        COMPLETED) break ;;
        FAILED | SUBMISSION_FAILED | FAILING | UNKNOWN) die "Spark tool ${app} failed with state ${state}" ;;
    esac
    sleep 5
done

state=$(kube -n spark-streaming get sparkapplication "${app}" -o jsonpath='{.status.applicationState.state}')
[[ "${state}" == COMPLETED ]] || die "Timed out waiting for Spark tool ${app}; state=${state}"
driver=$(kube -n spark-streaming get pods -l "sparkoperator.k8s.io/app-name=${app},spark-role=driver" -o jsonpath='{.items[0].metadata.name}')
logs=$(kube -n spark-streaming logs "${driver}")
printf '%s\n' "${logs}"
grep -Fq "${marker}" <<<"${logs}" || die "Spark tool ${app} did not emit marker ${marker}"
log "Spark tool ${app} completed and emitted ${marker}"
