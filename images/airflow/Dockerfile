FROM apache/airflow:3.2.2-python3.12

ARG AIRFLOW_VERSION=3.2.2
ARG KUBERNETES_PROVIDER_VERSION=10.19.0
ARG SFTP_PROVIDER_VERSION=5.8.1
ARG LITELLM_VERSION=1.84.0

RUN pip install --no-cache-dir \
    "apache-airflow==${AIRFLOW_VERSION}" \
    "apache-airflow-providers-cncf-kubernetes==${KUBERNETES_PROVIDER_VERSION}" \
    "apache-airflow-providers-sftp==${SFTP_PROVIDER_VERSION}" \
    "litellm==${LITELLM_VERSION}" \
    && pip check

COPY --chown=50000:0 dags/ /opt/airflow/dags/

USER 50000
