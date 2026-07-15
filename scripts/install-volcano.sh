#!/usr/bin/env bash

set -Eeuo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=scripts/lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"

assert_local_context
"${SCRIPT_DIR}/configure-helm-repositories.sh"
for image in \
    "docker.io/volcanosh/vc-controller-manager:v${VOLCANO_VERSION}" \
    "docker.io/volcanosh/vc-scheduler:v${VOLCANO_VERSION}" \
    "docker.io/volcanosh/vc-webhook-manager:v${VOLCANO_VERSION}"; do
    load_docker_image_to_kind "${image}"
done
chart="${ROOT_DIR}/platform/volcano"
helm dependency build --skip-refresh "${chart}"
helm --kube-context "${KUBE_CONTEXT}" upgrade --install volcano "${chart}" \
    --namespace volcano-system \
    -f "${chart}/values.yaml" \
    --atomic \
    --timeout 10m

kube apply -f "${ROOT_DIR}/platform/volcano/queues.yaml"
"${SCRIPT_DIR}/validate-volcano.sh"
