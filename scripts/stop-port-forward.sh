#!/usr/bin/env bash

set -Eeuo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=scripts/lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"

ensure_local_dirs
target=${1:-}
shopt -s nullglob
for pid_file in "${ROOT_DIR}/.local/run/"*.pid; do
    name=$(basename "${pid_file}" .pid)
    [[ -z "${target}" || "${name}" == "${target}" ]] || continue
    pid=$(<"${pid_file}")
    if [[ "${pid}" =~ ^[0-9]+$ ]] && kill -0 "${pid}" 2>/dev/null; then
        kill "${pid}" 2>/dev/null || true
        wait "${pid}" 2>/dev/null || true
    fi
    rm -f "${pid_file}"
done
log "Requested localhost port forwards stopped"
