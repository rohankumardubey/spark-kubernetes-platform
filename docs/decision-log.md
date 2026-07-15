# Decision Log

## 2026-07-16 — Pin Trivy 0.72.0 directly after the supply-chain incident

- **Context:** Trivy 0.69.4 and several setup/action tags were compromised in March 2026. Security tooling must not become an unverified bootstrap path.
- **Decision:** download the unaffected 0.72.0 binary directly into `.tools/bin`, pin every supported host archive's SHA-256 from the verified release checksum list, and avoid setup actions and mutable container tags.
- **Consequence:** filesystem and locally present project images are scanned without global installation. Unapproved CRITICAL findings fail CI; JSON reports stay under ignored `.local/results/trivy/`. The first scan led to removing unused vulnerable Derby and ZooKeeper JARs and an expiring, package-scoped exception for shaded Avro metadata that is not reachable through this JSON-only platform.

## 2026-07-15 — Recommend minimal because Docker memory is the binding constraint

- **Context:** The Apple Silicon host has 24 GiB RAM and 12 logical CPUs, but Docker Desktop exposes only 7.75 GiB to Linux containers.
- **Decision:** Build all profiles and recommend/install `minimal` first. Require at least 12 GiB Docker memory for `standard` and 20 GiB for `full`.
- **Consequence:** Standard/full manifests and validations can be completed now, but runtime acceptance is deferred until the Docker allocation is increased.

## 2026-07-15 — Spark 3.5.8 instead of Spark 4.x

- **Context:** Spark 4.1 is current, but Spark 3.5 has the longest-established Kafka/Iceberg/Scala 2.12 integration path. Iceberg explicitly marks 3.5 maintained.
- **Decision:** Pin Spark 3.5.8, Scala 2.12.18, Java 17, and matching connector artifacts.
- **Consequence:** The platform favors ecosystem compatibility and learning stability over Spark 4-only features. A future Spark 4 migration is a coordinated image/connector/catalog upgrade.

## 2026-07-15 — SeaweedFS replaces MinIO for local S3

- **Context:** The MinIO community repository was archived on 2026-04-25 and its latest community release instructs users to build the container from source. This does not meet the maintained, reproducibly consumable image requirement.
- **Decision:** Use maintained SeaweedFS 4.29 in single-node S3 mode.
- **Consequence:** The service name and scripts use `seaweedfs-s3`; S3A path-style behavior remains representative. It is not a behavioral substitute for testing MinIO-specific administration.

## 2026-07-15 — Hadoop catalog and S3A for the initial Iceberg catalog

- **Context:** A REST/JDBC catalog adds services and failure modes not required for the requested local learning path.
- **Decision:** Use `org.apache.iceberg.spark.SparkCatalog` with `type=hadoop` and warehouse `s3a://warehouse/iceberg`.
- **Consequence:** Catalog metadata is durable in object storage and easy to inspect, but multi-engine concurrent catalog coordination and authorization are outside scope.

## 2026-07-15 — `foreachBatch` with idempotent sink operations

- **Context:** Valid Iceberg rows and malformed dead-letter records are separate sinks. Spark cannot atomically commit both as one distributed transaction.
- **Decision:** Use one `foreachBatch` callback, `MERGE` valid events by `event_id`, and deterministic batch paths for invalid records.
- **Consequence:** Retries are practically idempotent per sink, but there can be a window where one sink commits before the other. Metrics and logs surface commit failures; documentation does not claim cross-sink exactly-once semantics.

## 2026-07-15 — No public service exposure

- **Context:** Every UI/API is for a developer on the same laptop.
- **Decision:** Use ClusterIP only and loopback-bound port forwards. No kind host port mappings are required.
- **Consequence:** Access is deliberate and ephemeral. Scripts track port-forward PIDs under `.local/run/` and stop them idempotently.
