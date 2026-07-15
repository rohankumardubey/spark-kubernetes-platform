#!/usr/bin/env bash

set -Eeuo pipefail

ROOT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
export ROOT_DIR
export PATH="${ROOT_DIR}/.tools/bin:${ROOT_DIR}/.venv/bin:${PATH}"
export HELM_CONFIG_HOME="${ROOT_DIR}/.cache/helm/config"
export HELM_CACHE_HOME="${ROOT_DIR}/.cache/helm/cache"
export HELM_DATA_HOME="${ROOT_DIR}/.cache/helm/data"

# shellcheck disable=SC1091
source "${ROOT_DIR}/config/versions.env"

CLUSTER_NAME="spark-local"
KUBE_CONTEXT="kind-spark-local"
export CLUSTER_NAME KUBE_CONTEXT

if [[ -x "${ROOT_DIR}/.tools/bin/kubectl" ]]; then
    KUBECTL="${ROOT_DIR}/.tools/bin/kubectl"
elif command -v kubectl >/dev/null 2>&1; then
    KUBECTL=$(command -v kubectl)
elif [[ -x /Applications/Docker.app/Contents/Resources/bin/kubectl ]]; then
    KUBECTL=/Applications/Docker.app/Contents/Resources/bin/kubectl
else
    KUBECTL=kubectl
fi
export KUBECTL

log() {
    printf '[spark-local] %s\n' "$*"
}

warn() {
    printf '[spark-local] WARNING: %s\n' "$*" >&2
}

die() {
    printf '[spark-local] ERROR: %s\n' "$*" >&2
    exit 1
}

require_command() {
    command -v "$1" >/dev/null 2>&1 || die "Required command not found: $1"
}

validate_profile() {
    case "${1:-}" in
        minimal | standard | full) ;;
        *) die "PROFILE must be one of: minimal, standard, full" ;;
    esac
}

kube() {
    "${KUBECTL}" --context "${KUBE_CONTEXT}" "$@"
}

context_exists() {
    "${KUBECTL}" config get-contexts -o name 2>/dev/null | grep -Fxq "${KUBE_CONTEXT}"
}

kind_cluster_exists() {
    command -v kind >/dev/null 2>&1 && kind get clusters 2>/dev/null | grep -Fxq "${CLUSTER_NAME}"
}

load_docker_image_to_kind() {
    local image=$1
    require_command docker
    require_command kind
    kind_cluster_exists || die "Cannot load ${image}; kind cluster ${CLUSTER_NAME} does not exist"
    if ! docker image inspect "${image}" >/dev/null 2>&1; then
        log "Pulling pinned image through Docker Desktop trust configuration: ${image}"
        docker pull "${image}"
    fi
    local arch node
    arch=$(docker version --format '{{.Server.Arch}}')
    while IFS= read -r node; do
        [[ -n "${node}" ]] || continue
        if docker exec "${node}" crictl inspecti "${image}" >/dev/null 2>&1; then
            continue
        fi
        log "Loading ${image} into ${node} for linux/${arch}"
        docker save "${image}" | docker exec -i "${node}" ctr \
            --namespace=k8s.io images import --platform "linux/${arch}" --snapshotter=overlayfs -
    done < <(kind get nodes --name "${CLUSTER_NAME}")
}

assert_local_context() {
    require_command "${KUBECTL}"
    context_exists || die "Context ${KUBE_CONTEXT} does not exist"
    kind_cluster_exists || die "Context ${KUBE_CONTEXT} is not backed by kind cluster ${CLUSTER_NAME}"
    local server
    server=$("${KUBECTL}" config view --raw -o "jsonpath={.clusters[?(@.name==\"${KUBE_CONTEXT}\")].cluster.server}" 2>/dev/null || true)
    [[ "${server}" == https://127.0.0.1:* || "${server}" == https://localhost:* ]] ||
        die "Refusing context with non-loopback API server: ${server:-unknown}"
}

docker_memory_bytes() {
    docker info --format '{{.MemTotal}}'
}

profile_memory_floor_bytes() {
    case "$1" in
        minimal) printf '%s\n' $((6 * 1024 * 1024 * 1024)) ;;
        standard) printf '%s\n' $((12 * 1024 * 1024 * 1024)) ;;
        full) printf '%s\n' $((20 * 1024 * 1024 * 1024)) ;;
    esac
}

profile_rank() {
    case "$1" in
        minimal) printf '1\n' ;;
        standard) printf '2\n' ;;
        full) printf '3\n' ;;
    esac
}

profile_at_least() {
    [[ $(profile_rank "$1") -ge $(profile_rank "$2") ]]
}

ensure_local_dirs() {
    mkdir -p "${ROOT_DIR}/.local/logs" "${ROOT_DIR}/.local/results" "${ROOT_DIR}/.local/run"
}
