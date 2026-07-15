# syntax=docker/dockerfile:1.8
FROM maven:3.9.12-eclipse-temurin-17 AS dependencies

COPY pom.xml /opt/build/pom.xml
RUN mvn --batch-mode --no-transfer-progress -f /opt/build/pom.xml package
ADD --checksum=sha256:a95983fd96e865d2bcdf911cc500e7c82808c27ab9fd226bf96732b6c3d8c46e \
    https://github.com/prometheus/jmx_exporter/releases/download/v1.6.0/jmx_prometheus_javaagent-1.6.0.jar \
    /opt/dependencies/jmx_prometheus_javaagent-1.6.0.jar

FROM spark:3.5.8-scala2.12-java17-python3-ubuntu

USER root

COPY --from=dependencies --chown=185:185 /opt/dependencies/ /opt/spark/jars/
COPY --chown=185:185 conf/log4j2.properties /opt/spark/conf/log4j2.properties
COPY --chown=185:185 conf/metrics.properties /opt/spark/conf/metrics.properties
COPY --chown=185:185 conf/prometheus.yaml /opt/spark/monitoring/prometheus.yaml
COPY --chown=185:185 smoke.py /opt/spark/tests/smoke.py

RUN mkdir -p /opt/spark/app /opt/spark/extra-certs /opt/spark/monitoring /opt/spark/work-dir /tmp/spark /tmp/ivy \
    && rm -f /opt/spark/jars/derby-10.14.2.0.jar \
        /opt/spark/jars/zookeeper-3.6.3.jar \
        /opt/spark/jars/zookeeper-jute-3.6.3.jar \
    && chown -R 185:185 /opt/spark/app /opt/spark/extra-certs /opt/spark/monitoring /opt/spark/tests /opt/spark/work-dir /tmp/spark /tmp/ivy \
    && chmod -R u=rwX,g=rX,o= /opt/spark/app /opt/spark/extra-certs /opt/spark/monitoring /opt/spark/tests /opt/spark/work-dir /tmp/spark /tmp/ivy

ENV PYSPARK_PYTHON=/usr/bin/python3 \
    PYSPARK_DRIVER_PYTHON=/usr/bin/python3 \
    TZ=UTC \
    LANG=C.UTF-8 \
    SPARK_LOCAL_DIRS=/tmp/spark \
    SSL_CERT_DIR=/opt/spark/extra-certs:/etc/ssl/certs

USER 185
WORKDIR /opt/spark/work-dir

HEALTHCHECK --interval=30s --timeout=10s --start-period=15s --retries=3 \
    CMD ["/opt/spark/bin/spark-submit", "--version"]
