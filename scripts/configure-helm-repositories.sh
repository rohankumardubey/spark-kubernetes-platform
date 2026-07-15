#!/usr/bin/env bash

set -Eeuo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=scripts/lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"

require_command helm
mkdir -p "${HELM_CONFIG_HOME}" "${HELM_CACHE_HOME}" "${HELM_DATA_HOME}"
helm repo add kubeflow-spark-operator https://kubeflow.github.io/spark-operator --force-update >/dev/null
helm repo add prometheus-community https://prometheus-community.github.io/helm-charts --force-update >/dev/null
helm repo add volcano https://volcano-sh.github.io/helm-charts --force-update >/dev/null
helm repo add apache-airflow https://airflow.apache.org --force-update >/dev/null
