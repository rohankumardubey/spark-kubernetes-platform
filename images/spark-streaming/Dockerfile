ARG PLATFORM_IMAGE=local/spark-platform:3.5.8-py3.10-r3
FROM ${PLATFORM_IMAGE}

COPY --chown=185:185 applications/kafka-iceberg-stream/app/main.py /opt/spark/app/main.py
COPY --chown=185:185 applications/kafka_iceberg_stream/app/validation.py /opt/spark/app/validation.py
COPY --chown=185:185 applications/kafka-iceberg-stream/app/query_iceberg.py /opt/spark/app/query_iceberg.py
COPY --chown=185:185 applications/kafka-iceberg-stream/app/validate_iceberg.py /opt/spark/app/validate_iceberg.py

USER 185
WORKDIR /opt/spark/work-dir
