#!/usr/bin/env bash

set -Eeuo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=scripts/lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"

assert_local_context
"${SCRIPT_DIR}/configure-helm-repositories.sh"
load_docker_image_to_kind docker.io/bitnamilegacy/postgresql:16.1.0-debian-11-r15
"${SCRIPT_DIR}/create-local-secrets.sh"
kube apply -f "${ROOT_DIR}/platform/quotas/airflow.yaml"
kube apply -f "${ROOT_DIR}/platform/airflow/rbac.yaml"
chart="${ROOT_DIR}/platform/airflow"
helm dependency build --skip-refresh "${chart}"
# The managed migration Job has an immutable pod template. Recreate it on
# upgrades so migrations always run with the current Airflow image.
kube -n airflow delete job airflow-run-airflow-migrations --ignore-not-found --wait=true
helm --kube-context "${KUBE_CONTEXT}" upgrade --install airflow "${chart}" \
    --namespace airflow \
    -f "${chart}/values.yaml" \
    --atomic \
    --timeout 15m
log "Airflow installed for finite Spark jobs only"
