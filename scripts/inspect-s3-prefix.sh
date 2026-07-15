#!/usr/bin/env bash

set -Eeuo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=scripts/lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"

[[ $# -ge 2 ]] || die "Usage: inspect-s3-prefix.sh <bucket> <prefix> [minimum]"
bucket=$1
prefix=$2
minimum=${3:-1}
assert_local_context
ensure_local_dirs

env_file="${ROOT_DIR}/.local/secrets/object-storage.env"
[[ -f "${env_file}" ]] || die "Local object-storage credential file does not exist"
set -a
# shellcheck disable=SC1090
source "${env_file}"
set +a

log_file="${ROOT_DIR}/.local/logs/s3-port-forward.log"
kube -n data-platform port-forward --address 127.0.0.1 service/seaweedfs-s3 8333:8333 >"${log_file}" 2>&1 &
forward_pid=$!
cleanup() {
    kill "${forward_pid}" >/dev/null 2>&1 || true
    wait "${forward_pid}" >/dev/null 2>&1 || true
}
trap cleanup EXIT

for _ in $(seq 1 30); do
    if nc -z 127.0.0.1 8333 >/dev/null 2>&1; then
        break
    fi
    sleep 1
done
nc -z 127.0.0.1 8333 >/dev/null 2>&1 || die "S3 port forward did not become ready"
python3 "${ROOT_DIR}/scripts/list-s3.py" --bucket "${bucket}" --prefix "${prefix}" --minimum "${minimum}"
