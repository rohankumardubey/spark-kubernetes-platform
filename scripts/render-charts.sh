#!/usr/bin/env bash

set -Eeuo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=scripts/lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"

require_command helm
"${SCRIPT_DIR}/configure-helm-repositories.sh"
render_dir="${ROOT_DIR}/.cache/rendered"
rm -rf "${render_dir}"
mkdir -p "${render_dir}"

dependency_charts=(
    platform/spark-operator
    platform/monitoring
    platform/volcano
    platform/airflow
)
for relative_chart in "${dependency_charts[@]}"; do
    helm dependency build --skip-refresh "${ROOT_DIR}/${relative_chart}"
done

render() {
    local output=$1
    local release=$2
    local namespace=$3
    local chart=$4
    shift 4
    helm lint "${chart}" "$@"
    helm template "${release}" "${chart}" --namespace "${namespace}" \
        --api-versions monitoring.coreos.com/v1/PodMonitor \
        --api-versions monitoring.coreos.com/v1/PrometheusRule \
        --api-versions sparkoperator.k8s.io/v1beta2/SparkApplication \
        --api-versions sparkoperator.k8s.io/v1alpha1/SparkConnect \
        "$@" >"${render_dir}/${output}.yaml"
}

batch_chart="${ROOT_DIR}/applications/batch-example/chart"
for profile in minimal standard; do
    render "batch-${profile}" spark-batch-example spark-batch "${batch_chart}" \
        -f "${batch_chart}/values.yaml" -f "${batch_chart}/values-${profile}.yaml"
done
render batch-full spark-batch-example spark-batch "${batch_chart}" \
    -f "${batch_chart}/values.yaml" -f "${batch_chart}/values-standard.yaml" -f "${batch_chart}/values-full.yaml"

stream_chart="${ROOT_DIR}/applications/kafka-iceberg-stream/chart"
for profile in standard full; do
    render "stream-${profile}" kafka-iceberg-stream spark-streaming "${stream_chart}" \
        -f "${stream_chart}/values.yaml" -f "${stream_chart}/values-${profile}.yaml"
done
render stream-query iceberg-query spark-streaming "${stream_chart}" \
    -f "${stream_chart}/values.yaml" --set stream.enabled=false --set tool.enabled=true

operator_chart="${ROOT_DIR}/platform/spark-operator"
render operator-minimal spark-operator spark-operator "${operator_chart}" \
    -f "${operator_chart}/values.yaml"
render operator-full spark-operator spark-operator "${operator_chart}" \
    -f "${operator_chart}/values.yaml" -f "${operator_chart}/values-full.yaml"

monitoring_chart="${ROOT_DIR}/platform/monitoring"
render monitoring-standard spark-monitoring monitoring "${monitoring_chart}" \
    -f "${monitoring_chart}/values-standard.yaml"
render monitoring-full spark-monitoring monitoring "${monitoring_chart}" \
    -f "${monitoring_chart}/values-standard.yaml" -f "${monitoring_chart}/values-full.yaml"

render volcano volcano volcano-system "${ROOT_DIR}/platform/volcano" \
    -f "${ROOT_DIR}/platform/volcano/values.yaml"
render airflow airflow airflow "${ROOT_DIR}/platform/airflow" \
    -f "${ROOT_DIR}/platform/airflow/values.yaml"
render spark-connect spark-connect spark-interactive "${ROOT_DIR}/platform/spark-connect" \
    -f "${ROOT_DIR}/platform/spark-connect/values.yaml"

python3 "${SCRIPT_DIR}/validate_rendered_security.py" "${render_dir}"
log "All Helm charts and profiles rendered under .cache/rendered"
