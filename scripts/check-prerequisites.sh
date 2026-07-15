#!/usr/bin/env bash

set -Eeuo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=scripts/lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"

profile=${1:-minimal}
validate_profile "${profile}"

require_command docker
require_command kind
require_command helm
require_command "${KUBECTL}"
require_command jq
require_command yq

docker version >/dev/null 2>&1 || die "Docker engine is not reachable"
docker_arch=$(docker version --format '{{.Server.Arch}}')
case "${docker_arch}" in
    amd64 | arm64) ;;
    *) die "Unsupported Docker architecture: ${docker_arch}" ;;
esac

available=$(docker_memory_bytes)
required=$(profile_memory_floor_bytes "${profile}")
if [[ "${available}" -lt "${required}" ]]; then
    die "PROFILE=${profile} requires at least ${required} Docker bytes; detected ${available}. Increase Docker Desktop memory or choose a smaller profile."
fi

available_gib=$((available / 1024 / 1024 / 1024))
log "Prerequisites passed for PROFILE=${profile}; Docker architecture=${docker_arch}, memory=${available_gib} GiB"
