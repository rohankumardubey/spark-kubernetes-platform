#!/usr/bin/env bash

set -Eeuo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=scripts/lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"

profile=${1:-minimal}
validate_profile "${profile}"
assert_local_context
require_command helm
"${SCRIPT_DIR}/configure-helm-repositories.sh"

for image in \
    "ghcr.io/kubeflow/spark-operator/controller:${SPARK_OPERATOR_VERSION}" \
    "ghcr.io/kubeflow/spark-operator/kubectl:${SPARK_OPERATOR_VERSION}"; do
    load_docker_image_to_kind "${image}"
done

chart="${ROOT_DIR}/platform/spark-operator"
helm dependency build --skip-refresh "${chart}"
values_args=(-f "${chart}/values.yaml")
if [[ "${profile}" == full ]]; then
    values_args+=(-f "${chart}/values-full.yaml")
fi

helm --kube-context "${KUBE_CONTEXT}" upgrade --install spark-operator "${chart}" \
    --namespace spark-operator \
    "${values_args[@]}" \
    --atomic \
    --timeout 5m

"${SCRIPT_DIR}/validate-operator.sh"
