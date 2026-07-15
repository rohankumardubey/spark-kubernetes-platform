#!/usr/bin/env bash

set -Eeuo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=scripts/lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"

host_memory=$(sysctl -n hw.memsize 2>/dev/null || awk '/MemTotal/ {print $2 * 1024}' /proc/meminfo)
host_cpu=$(sysctl -n hw.logicalcpu 2>/dev/null || getconf _NPROCESSORS_ONLN)
os_name=$(sw_vers -productName 2>/dev/null || uname -s)
os_version=$(sw_vers -productVersion 2>/dev/null || uname -r)
arch=$(uname -m)

printf 'os=%s %s\n' "${os_name}" "${os_version}"
printf 'architecture=%s\n' "${arch}"
printf 'host_cpus=%s\n' "${host_cpu}"
printf 'host_memory_bytes=%s\n' "${host_memory}"
df -h "${ROOT_DIR}" | sed -n '1,2p'

if docker version >/dev/null 2>&1; then
    docker version --format 'docker_client={{.Client.Version}} docker_server={{.Server.Version}} server_arch={{.Server.Arch}}'
    docker info --format 'docker_cpus={{.NCPU}} docker_memory_bytes={{.MemTotal}} storage_driver={{.Driver}}'
else
    printf 'docker=unavailable\n'
fi

if "${KUBECTL}" version --client >/dev/null 2>&1; then
    "${KUBECTL}" version --client -o json | jq -r '"kubectl=" + .clientVersion.gitVersion'
    current_context=$("${KUBECTL}" config current-context 2>/dev/null || true)
    printf 'kubectl_current_context=%s\n' "${current_context:-none}"
    printf 'kubectl_contexts='
    "${KUBECTL}" config get-contexts -o name 2>/dev/null | paste -sd, - || true
    printf '\n'
else
    printf 'kubectl=unavailable\n'
fi

for tool in kind helm git make python3 java shellcheck shfmt yamllint kubeconform hadolint gitleaks trivy jq yq; do
    if command -v "${tool}" >/dev/null 2>&1; then
        printf '%s=%s\n' "${tool}" "$(command -v "${tool}")"
    else
        printf '%s=missing\n' "${tool}"
    fi
done
