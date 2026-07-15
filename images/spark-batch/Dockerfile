ARG PLATFORM_IMAGE=local/spark-platform:3.5.8-py3.10-r3
FROM ${PLATFORM_IMAGE}

COPY --chown=185:185 applications/batch-example/app/main.py /opt/spark/app/main.py
COPY --chown=185:185 applications/batch_example/app/logic.py /opt/spark/app/logic.py

USER 185
WORKDIR /opt/spark/work-dir
