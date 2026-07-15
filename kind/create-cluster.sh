#!/usr/bin/env bash

set -Eeuo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=scripts/lib/common.sh
source "${SCRIPT_DIR}/../scripts/lib/common.sh"

profile=${1:-minimal}
validate_profile "${profile}"
"${ROOT_DIR}/scripts/check-prerequisites.sh" "${profile}"

if context_exists && ! kind_cluster_exists; then
    die "Context ${KUBE_CONTEXT} exists but kind does not report cluster ${CLUSTER_NAME}; refusing to reuse it"
fi

if kind_cluster_exists; then
    if ! context_exists; then
        log "Known kind cluster exists; exporting only its kubeconfig context"
        kind export kubeconfig --name "${CLUSTER_NAME}"
    fi
    assert_local_context
    log "Dedicated cluster already exists; creation is idempotently complete"
else
    config="${SCRIPT_DIR}/cluster.yaml"
    if [[ "${profile}" != minimal ]]; then
        config="${SCRIPT_DIR}/cluster-multi-node.yaml"
    fi
    log "Creating kind cluster ${CLUSTER_NAME} from $(basename "${config}")"
    kind create cluster \
        --name "${CLUSTER_NAME}" \
        --image "${KIND_NODE_IMAGE}" \
        --config "${config}" \
        --wait 180s
fi

assert_local_context
kube cluster-info
kube get nodes -o wide
"${ROOT_DIR}/scripts/validate-cluster.sh"
