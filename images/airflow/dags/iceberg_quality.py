from __future__ import annotations

from datetime import UTC, datetime
from time import monotonic, sleep

from airflow.providers.cncf.kubernetes.hooks.kubernetes import KubernetesHook
from airflow.providers.cncf.kubernetes.operators.spark_kubernetes import SparkKubernetesOperator
from airflow.sdk import dag, task
from kubernetes.client.exceptions import ApiException

APPLICATION_NAME = "airflow-iceberg-quality"
TERMINAL_STATES = {"COMPLETED", "FAILED", "SUBMISSION_FAILED", "UNKNOWN"}


@dag(
    dag_id="iceberg_quality",
    schedule=None,
    start_date=datetime(2026, 1, 1, tzinfo=UTC),
    catchup=False,
    max_active_runs=1,
    tags=["spark", "iceberg", "finite"],
)
def iceberg_quality() -> None:
    @task
    def ensure_no_duplicate_submission() -> str:
        hook = KubernetesHook(conn_id="kubernetes_default", in_cluster=True)
        api = hook.custom_object_client
        try:
            application = api.get_namespaced_custom_object(
                group="sparkoperator.k8s.io",
                version="v1beta2",
                namespace="spark-batch",
                plural="sparkapplications",
                name=APPLICATION_NAME,
            )
        except ApiException as exc:
            if exc.status == 404:
                return "submission slot is empty"
            raise
        state = application.get("status", {}).get("applicationState", {}).get("state", "")
        if state not in TERMINAL_STATES:
            raise RuntimeError(f"refusing duplicate submission while {APPLICATION_NAME} is {state}")
        api.delete_namespaced_custom_object(
            group="sparkoperator.k8s.io",
            version="v1beta2",
            namespace="spark-batch",
            plural="sparkapplications",
            name=APPLICATION_NAME,
        )
        deadline = monotonic() + 60
        while monotonic() < deadline:
            try:
                api.get_namespaced_custom_object(
                    group="sparkoperator.k8s.io",
                    version="v1beta2",
                    namespace="spark-batch",
                    plural="sparkapplications",
                    name=APPLICATION_NAME,
                )
            except ApiException as exc:
                if exc.status == 404:
                    break
                raise
            sleep(1)
        else:
            raise RuntimeError(f"timed out deleting prior {APPLICATION_NAME}")
        return f"removed prior terminal application in state {state}"

    submit = SparkKubernetesOperator(
        task_id="submit_iceberg_quality",
        namespace="spark-batch",
        application_file="iceberg_quality_sparkapplication.yaml",
        kubernetes_conn_id="kubernetes_default",
        get_logs=True,
        log_events_on_failure=True,
        reattach_on_restart=True,
        delete_on_termination=False,
        random_name_suffix=False,
        startup_timeout_seconds=300,
        success_run_history_limit=1,
    )
    ensure_no_duplicate_submission() >> submit


iceberg_quality()
