#!/usr/bin/env bash

set -Eeuo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=scripts/lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"

assert_local_context
ensure_local_dirs
kube -n airflow wait pod -l component=scheduler --for=condition=Ready --timeout=5m
scheduler=$(kube -n airflow get pod -l component=scheduler -o jsonpath='{.items[0].metadata.name}')
kube -n airflow exec "${scheduler}" -- airflow dags list 2>/dev/null | grep -Fq iceberg_quality ||
    die "Airflow did not parse the iceberg_quality DAG"
kube -n airflow exec "${scheduler}" -- airflow dags unpause iceberg_quality >/dev/null

previous_uid=$(kube -n spark-batch get sparkapplication airflow-iceberg-quality \
    -o jsonpath='{.metadata.uid}' 2>/dev/null || true)
run_id="spark-local-$(date -u +%Y%m%dT%H%M%SZ)"
kube -n airflow exec "${scheduler}" -- airflow dags trigger iceberg_quality --run-id "${run_id}"

deadline=$((SECONDS + 600))
while ((SECONDS < deadline)); do
    current_uid=$(kube -n spark-batch get sparkapplication airflow-iceberg-quality \
        -o jsonpath='{.metadata.uid}' 2>/dev/null || true)
    if [[ -z "${current_uid}" || "${current_uid}" == "${previous_uid}" ]]; then
        sleep 5
        continue
    fi
    state=$(kube -n spark-batch get sparkapplication airflow-iceberg-quality \
        -o jsonpath='{.status.applicationState.state}' 2>/dev/null || true)
    case "${state}" in
        COMPLETED) break ;;
        FAILED | SUBMISSION_FAILED | FAILING | UNKNOWN) die "Airflow SparkApplication entered ${state}" ;;
    esac
    sleep 5
done
[[ "${state:-}" == COMPLETED ]] || die "Airflow finite SparkApplication did not complete"
driver=$(kube -n spark-batch get pods \
    -l 'sparkoperator.k8s.io/app-name=airflow-iceberg-quality,spark-role=driver' \
    -o jsonpath='{.items[0].metadata.name}')
driver_log="${ROOT_DIR}/.local/results/airflow-iceberg-quality-driver.log"
kube -n spark-batch logs "${driver}" | tee "${driver_log}" >/dev/null
grep -Fq ICEBERG_QUERY_COUNT= "${driver_log}" ||
    die "Airflow-submitted driver log lacks the Iceberg result marker"
log "Airflow acceptance passed: finite SparkApplication completed and driver logs were collected"
