#!/usr/bin/env bash

set -Eeuo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=scripts/lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"

assert_local_context
require_command helm
kube get namespace spark-interactive >/dev/null
kube get crd sparkconnects.sparkoperator.k8s.io >/dev/null
kube -n spark-interactive get secret object-storage-credentials >/dev/null ||
    die "Generate and apply local object-storage credentials before Spark Connect"

helm upgrade --install spark-connect "${ROOT_DIR}/platform/spark-connect" \
    --kube-context "${KUBE_CONTEXT}" \
    --namespace spark-interactive \
    --wait --timeout 5m

"${SCRIPT_DIR}/validate-spark-connect.sh"
