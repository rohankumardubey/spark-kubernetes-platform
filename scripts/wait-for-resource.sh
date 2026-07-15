#!/usr/bin/env bash

set -Eeuo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=scripts/lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"

[[ $# -ge 4 ]] || die "Usage: wait-for-resource.sh <namespace> <resource> <condition> <timeout>"
namespace=$1
resource=$2
condition=$3
timeout=$4

assert_local_context
kube -n "${namespace}" wait "${resource}" --for="condition=${condition}" --timeout="${timeout}"
