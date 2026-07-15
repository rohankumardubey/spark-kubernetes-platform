# Spark on Kubernetes, locally

This repository builds a production-inspired Apache Spark 3.5 platform in a dedicated kind cluster. It includes a custom non-root Spark image, Kubeflow Spark Operator, deterministic batch and Kafka-to-Iceberg streaming applications, S3-compatible storage, durable checkpoints, monitoring, Spark History Server, and optional Volcano, Airflow, and Spark Connect components.

Nothing is exposed publicly. Every service is a ClusterIP and developer access uses a port forward bound to `127.0.0.1`. Every cluster command is pinned to context `kind-spark-local`.

```mermaid
flowchart LR
    Producer["Python producer"] --> Kafka["Kafka customer-events"]
    Kafka --> Spark["Structured Streaming\nvalidate + watermark + dedupe"]
    Spark --> Iceberg["Iceberg table"]
    Spark --> DLQ["Dead-letter objects"]
    Spark --> Checkpoint["S3A checkpoint"]
    Operator["Spark Operator"] --> Spark
    Airflow["Airflow: finite jobs only"] --> Operator
    Connect["Spark Connect"] --> Iceberg
    Metrics["Prometheus / Grafana / History"] --> Spark
```

## Hardware and profiles

| Profile | Components | Docker Desktop allocation |
|---|---|---:|
| `minimal` | kind, operator, custom image, deterministic batch job | 6 GiB minimum |
| `standard` | minimal + Kafka, SeaweedFS S3, Iceberg stream, Prometheus, History Server | 12 GiB minimum |
| `full` | standard + Volcano, Grafana, Airflow, Spark Connect, failure labs | 20 GiB minimum |

The detected host has 24 GiB RAM and 12 CPUs, but Docker currently has about 7.75 GiB. Therefore `minimal` is the safe recommendation. `scripts/check-prerequisites.sh` refuses profiles that exceed the Docker allocation.

## Quick start

```bash
make bootstrap-tools
make ci
make install PROFILE=minimal
make status
make validate PROFILE=minimal
```

The installer is phase-ordered and idempotent. It first checks resources, creates only `spark-local`, validates DNS/storage, builds and smoke-tests images, installs the operator, and accepts the batch application. Logs and evidence are written below ignored `.local/` paths.

To enable `standard`, first assign at least 12 GiB memory to Docker Desktop and restart Docker, then run:

```bash
make install PROFILE=standard
make validate PROFILE=standard
```

For `full`, assign at least 20 GiB and use `PROFILE=full`. Do not treat multiple containers on one laptop as machine-level high availability.

## Verification and data operations

The minimal batch result is deterministic:

```text
BATCH_RESULT=[{"count":3,"status":"ACTIVE","total_score":60},{"count":1,"status":"INACTIVE","total_score":5}]
```

For a deployed standard profile:

```bash
make produce-events
make query-iceberg
./scripts/inspect-s3-prefix.sh dead-letter customer-events 1
./scripts/inspect-s3-prefix.sh spark-checkpoints customer-events/main 1
make integration-test PROFILE=standard
```

The stream keeps Kafka topic, partition, offset, and timestamp columns. It routes malformed, missing-field, and excessively late records to the dead-letter bucket, and merges valid events by `event_id` into `local.customer.customer_events`.

## Local UIs and APIs

```bash
make port-forward PROFILE=standard
# History Server: http://127.0.0.1:18080
# Prometheus:     http://127.0.0.1:9090
```

With `PROFILE=full`, the same command also starts loopback forwards for Grafana (`http://127.0.0.1:3000`), Airflow (`http://127.0.0.1:8080`), and Spark Connect (`sc://127.0.0.1:15002`). Grafana and Airflow credentials are generated under ignored `.local/secrets/`; they are never printed. Read the corresponding `*-admin-user` and `*-admin-password` files when you need to log in. Stop forwards with `make stop-port-forward`.

The Spark Connect example is:

```bash
./scripts/run-spark-connect-client.sh
```

## Complete demonstration

Run the full batch, streaming, Iceberg, Spark Connect, Airflow, Volcano, and UI demonstration with one command:

```bash
make demo-all
```

The command reuses a complete full-profile deployment. If required full-profile components are missing, it first runs the idempotent full installer. Stop all project Spark workloads and localhost forwards with:

```bash
make stop-all
```

`make stop-all` preserves Kafka, object storage, monitoring, Airflow, PVC data, credentials, and the `spark-local` cluster. Use `make cleanup` only when you intend to delete the complete local cluster and its in-cluster data.

## Failure and recovery exercises

Run these only against an accepted standard/full deployment:

```bash
make test-executor-failure
make test-driver-failure
make test-resource-quota
make test-checkpoint-recovery
make test-new-checkpoint
make test-invalid-kafka
make test-object-storage-interruption
make test-volcano-scheduling       # full only
```

Each destructive exercise asserts `kind-spark-local`, captures evidence under `.local/results/`, and uses a cleanup trap or explicit restoration. See [failure exercises](docs/failure-exercises.md) before running them.

## Operations and cleanup

```bash
make status
make diagnostics
make stop-workloads
make cleanup
```

`make stop-workloads` preserves platform services and data. `make cleanup` deletes only the kind cluster named `spark-local` and the exact `local/spark-*` images owned by this project. Generated credentials and evidence remain on disk so they can be audited; remove `.local/` manually only if you intend to discard them.

More detail:

- [Getting started](docs/getting-started.md)
- [Architecture](ARCHITECTURE.md) and [diagrams](docs/architecture-diagrams.md)
- [Compatibility matrix](COMPATIBILITY_MATRIX.md)
- [Operations](docs/operations.md)
- [Troubleshooting](docs/troubleshooting.md)
- [Implementation phase evidence](IMPLEMENTATION_PLAN.md)

## Known limitations

- kind, Kafka, SeaweedFS, and optional replicas all share one physical laptop; this is behavior testing, not HA.
- kindnet does not enforce the committed NetworkPolicy intent. ClusterIP plus loopback forwarding is the active local boundary.
- The Hadoop Iceberg catalog has no multi-tenant authorization or catalog-service coordination.
- Iceberg and dead-letter commits are individually retry-safe but are not one distributed transaction.
- Kafka lag is inferred from Spark progress without a dedicated exporter.
- The local Spark Connect endpoint has no authentication layer and must never be publicly exposed.
- Platform image `r2` deliberately omits vulnerable, unused embedded Derby and ZooKeeper JARs; Hive-metastore or ZooKeeper-backed experiments need a reviewed derivative image.
- Standard/full runtime acceptance requires increasing Docker Desktop memory; static rendering alone is never reported as runtime success.
