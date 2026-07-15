# Architecture diagrams

## Workload ownership

```mermaid
flowchart TB
    Helm["Helm release"] --> CR["SparkApplication CR"]
    Airflow["Airflow finite DAG"] --> Finite["Finite SparkApplication CR"]
    Operator["Spark Operator"] --> Driver["Driver pod"]
    CR --> Operator
    Finite --> Operator
    Driver --> Executors["Executor pods"]
    ConnectCR["SparkConnect v1alpha1 CR"] --> Operator
    Operator --> Connect["Connect server + executors"]
```

Helm/Kubernetes owns the long-running stream. Airflow submits finite validation or maintenance jobs and never holds a permanent task open for streaming.

## Recovery boundary

```mermaid
sequenceDiagram
    participant Kafka
    participant Query as Structured Streaming
    participant CP as S3 checkpoint
    participant Iceberg
    Kafka->>Query: partition offsets
    Query->>Iceberg: idempotent MERGE by event_id
    Query->>CP: commit query offsets/state
    Note over Query,CP: driver stops
    CP->>Query: restore offsets/state
    Kafka->>Query: only offsets after committed checkpoint
```

A new checkpoint does not inherit those offsets or state. The educational new-checkpoint test relies on Iceberg `MERGE` to keep replayed event IDs idempotent.

## Security boundary

```mermaid
flowchart LR
    Host["Developer"] -->|"127.0.0.1 port-forward"| API["Selected ClusterIP"]
    API --> Namespace["Dedicated namespace"]
    DriverSA["Namespace-scoped driver SA"] -->|"pods/services; named secrets"| KubeAPI["Kubernetes API"]
    Executor["Non-root executor"] --> Driver
    Internet(("Public network")) -. "no Ingress / NodePort / LB" .-> API
```
