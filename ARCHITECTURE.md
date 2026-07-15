# Architecture

## Local production-inspired topology

```mermaid
flowchart TB
    Dev["Developer machine"] -->|"Docker Desktop; loopback access only"| Kind["kind: spark-local\ncontext: kind-spark-local"]
    Kind --> Operator["spark-operator\ncontroller + webhook"]
    Kind --> Batch["spark-batch\ndriver + executors"]
    Kind --> Stream["spark-streaming\ndriver + executors"]
    Kind --> Interactive["spark-interactive\nSpark Connect (full)"]
    Kind --> Data["data-platform\nKafka KRaft + SeaweedFS S3"]
    Kind --> Mon["monitoring\nPrometheus + Grafana + History Server"]
    Kind --> Volcano["volcano-system\ngang scheduler (full)"]
    Kind --> Airflow["airflow\nfinite jobs only (full)"]

    Producer["Python producer"] --> Kafka["Kafka topic\ncustomer-events"]
    Kafka --> Streaming["Structured Streaming\nschema + watermark + dedupe"]
    Streaming --> Valid["Iceberg\nlocal.customer.customer_events"]
    Streaming --> Invalid["dead-letter S3 prefix"]
    Streaming --> Checkpoint["durable S3 checkpoint"]
    Streaming --> EventLogs["Spark event logs"]
    EventLogs --> History["Spark History Server"]
```

No NodePort, LoadBalancer, Ingress, host-network, or public bind is used. Developer access is through explicit `kubectl --context kind-spark-local port-forward --address 127.0.0.1 ...` commands.

## Spark control plane and workload lifecycle

The Spark Operator watches only labeled workload namespaces. A Helm application release creates a `SparkApplication`; it does not create a generic Deployment. The operator validates/defaults the CR, submits the driver, and records state. The driver uses a namespace-scoped service account to create and observe executor pods and driver/executor Services. Executors never receive broader controller permissions.

```mermaid
sequenceDiagram
    participant Helm
    participant API as Kubernetes API
    participant Operator as Spark Operator
    participant Driver as Spark driver
    participant Exec as Spark executors
    Helm->>API: Apply SparkApplication v1beta2
    API->>Operator: Reconcile event
    Operator->>API: Create driver pod
    Driver->>API: Create/list/watch executors + Services
    API->>Exec: Schedule executor pods
    Exec->>Driver: Register and execute tasks
    Driver->>API: Delete executors and report termination
    Operator->>API: Update CR state
```

Batch jobs use `Never` restart after successful completion and bounded failure retries. Streaming uses `Always`/on-failure semantics appropriate to an operator-owned service. Airflow never owns the permanent stream; it submits only finite maintenance, quality, aggregation, and backfill applications.

## Namespace and security boundaries

| Namespace | Responsibility | Principal boundary |
|---|---|---|
| `spark-operator` | Reconciliation and webhook | Operator service accounts and chart RBAC |
| `spark-batch` | Finite driver/executor pods | `spark-batch-driver` Role/RoleBinding |
| `spark-streaming` | Long-running stream | `spark-streaming-driver` Role/RoleBinding |
| `spark-interactive` | Spark Connect | `spark-interactive-driver`, conservative quota |
| `data-platform` | Kafka and S3-compatible storage | Internal ClusterIP services, Secrets referenced by name |
| `monitoring` | Metrics and history | Read-only scrape/discovery roles |
| `volcano-system` | Optional scheduling plane | Upstream controller/scheduler RBAC |
| `airflow` | Optional finite-job orchestrator | Airflow's own namespace plus a restricted submitter binding in `spark-batch` |

`ResourceQuota` is the total namespace budget. `LimitRange` supplies or constrains per-container defaults. Both are deliberately conservative and profile-specific. Driver and executor pod templates require non-root execution, `RuntimeDefault` seccomp, no privilege escalation, all Linux capabilities dropped, read-only service-account tokens on executors, and explicit writable `emptyDir` mounts for `/tmp`, Ivy cache, and Spark local directories.

NetworkPolicy resources express intended allow-lists, but kind's default kindnet CNI does not enforce NetworkPolicy. The manifests are useful policy documentation and become enforceable if a compatible CNI is selected; local safety still relies on ClusterIP services and loopback-only port forwarding.

## Data flow and consistency

The producer sends deterministic valid, duplicate, late, and malformed JSON values to `customer-events`. The stream preserves Kafka topic, partition, offset, and timestamp before parsing. Pure transformation functions enforce the explicit schema and required fields. Invalid JSON or missing keys goes to the dead-letter S3 destination with source metadata and ingestion time.

Valid rows receive UTC event/ingestion timestamps, a watermark, and `event_id` deduplication. `foreachBatch` is used because a single streaming query must make two distinct durable writes (Iceberg and dead-letter storage) and publish application counters. A micro-batch can be retried after a driver failure; Iceberg commits are atomic, but the two sinks are not a distributed transaction. The implementation makes the valid-table write idempotent with `MERGE` on `event_id` and writes dead-letter output into deterministic batch paths. This gives practical retry safety without claiming exactly-once across both sinks.

The primary table is `local.customer.customer_events` in a Hadoop catalog at `s3a://warehouse/iceberg`. SeaweedFS provides the local S3 API because the MinIO community project is archived. S3A uses path-style access and a Kubernetes-internal endpoint. Generated credentials are injected with `secretKeyRef`; no literal credential is in a chart or manifest.

## Checkpoint semantics

The production-like query owns exactly one checkpoint path: `s3a://spark-checkpoints/customer-events/main/`. Deployment validation refuses a second live `SparkApplication` with the same path. Recreating the application with the same query structure and checkpoint resumes Kafka offsets and state. A new path is a new logical query; Kafka starting-offset options are evaluated again and prior state/watermarks are absent. The recovery exercises record table counts and Kafka offsets before and after both cases.

## Scheduling

Normal Kubernetes scheduling must pass first. In the full profile, Volcano queues separate critical, standard, and interactive capacity. Spark applications opt in explicitly and supply numeric minimum CPU/memory values; the chart never parses strings such as `512m` to derive gang size. A PodGroup represents the driver plus the minimum useful executor fleet, so the application waits when the whole group cannot fit.

On a single laptop, Volcano demonstrates admission and gang behavior only. Multiple operator replicas, kind workers, or storage replicas do not provide physical-machine high availability.

## Observability

Four layers are monitored:

1. **Operator:** reconciliation, webhook, work queue, and controller errors.
2. **Kubernetes:** node/pod CPU and memory, pod phase, restarts, quota, and scheduling.
3. **Spark runtime:** driver/executor JVM, heap, GC, executors, task failures, input and processed rates, batch duration.
4. **Application:** last successful batch, invalid/duplicate counts, checkpoint failures, and Iceberg commit failures.

JMX Exporter is baked into the Spark platform image. Prometheus discovery uses PodMonitor/ServiceMonitor when the Prometheus Operator is enabled. Spark event logs land in `s3a://spark-event-logs`; a Spark 3.5.8 History Server reads the same location. The standard profile keeps a small Prometheus footprint and omits Grafana; full enables the provisioned dashboard.

## Optional services

Airflow uses a finite `SparkKubernetesOperator` task with deterministic application naming and reattachment. It waits, captures driver logs, and preserves CR status for diagnostics before cleanup. It is not a stream supervisor.

Spark Connect runs in `spark-interactive` through the operator's `SparkConnect` CR, a restricted service account, an internal ClusterIP, and loopback forwarding. This local example has no authentication gateway; being internal is a safety boundary, not a production security design.

