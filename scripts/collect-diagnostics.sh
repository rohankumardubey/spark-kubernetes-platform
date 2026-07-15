#!/usr/bin/env bash

set -Eeuo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=scripts/lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"

assert_local_context
ensure_local_dirs
timestamp=$(date -u +%Y%m%dT%H%M%SZ)
output_dir="${ROOT_DIR}/.local/diagnostics/${timestamp}"
mkdir -p "${output_dir}"

redact() {
    sed -E \
        -e 's/(AWS_ACCESS_KEY_ID|AWS_SECRET_ACCESS_KEY|password|token|secret|fernet[-_ ]?key)([=: ]+)[^ ,}\"]+/\1\2[REDACTED]/Ig' \
        -e 's/(Authorization: Bearer )[A-Za-z0-9._-]+/\1[REDACTED]/Ig'
}

capture() {
    local name=$1
    shift
    { "$@" 2>&1 || true; } | redact >"${output_dir}/${name}.txt"
}

capture context "${KUBECTL}" config current-context
capture cluster-info kube cluster-info
capture nodes kube get nodes -o wide
capture namespaces kube get namespaces
capture sparkapplications kube get sparkapplications --all-namespaces -o wide
capture sparkconnects kube get sparkconnects --all-namespaces -o wide
capture pods kube get pods --all-namespaces -o wide
capture quotas kube get resourcequota,limitrange --all-namespaces -o wide
capture events kube get events --all-namespaces --sort-by=.metadata.creationTimestamp
capture podgroups kube get podgroups.scheduling.volcano.sh --all-namespaces -o wide
capture queues kube get queues.scheduling.volcano.sh -o wide
capture data-platform kube -n data-platform get statefulsets,pods,services,pvc,jobs -o wide
capture monitoring kube -n monitoring get deployments,statefulsets,pods,services,podmonitors,prometheusrules -o wide

while read -r namespace pod; do
    [[ -n "${namespace:-}" && -n "${pod:-}" ]] || continue
    capture "describe-${namespace}-${pod}" kube -n "${namespace}" describe "pod/${pod}"
done < <(kube get pods --all-namespaces -l app.kubernetes.io/part-of=spark-local \
    -o jsonpath='{range .items[*]}{.metadata.namespace}{" "}{.metadata.name}{"\n"}{end}' 2>/dev/null || true)

operator_pod=$(kube -n spark-operator get pods -l app.kubernetes.io/name=spark-operator -o name 2>/dev/null | head -1 || true)
[[ -z "${operator_pod}" ]] || capture operator-logs kube -n spark-operator logs "${operator_pod}" --all-containers --tail=500

for namespace in spark-batch spark-streaming spark-interactive; do
    while IFS= read -r pod; do
        [[ -z "${pod}" ]] && continue
        capture "${namespace}-${pod}-logs" kube -n "${namespace}" logs "pod/${pod}" --all-containers --tail=1000
    done < <(kube -n "${namespace}" get pods -l app.kubernetes.io/part-of=spark-local -o jsonpath='{range .items[*]}{.metadata.name}{"\n"}{end}' 2>/dev/null || true)
done

archive="${ROOT_DIR}/diagnostics-${timestamp}.tar.gz"
tar -czf "${archive}" -C "${output_dir}" .
log "Redacted diagnostics written to ${archive} (generated archive is Git-ignored)"
