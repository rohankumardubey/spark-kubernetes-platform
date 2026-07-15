# Compatibility Matrix

This matrix was selected on 2026-07-15 for a Darwin/ARM64 host. All images must publish `linux/arm64`; the image validation phase verifies manifests before any kind workload is installed.

## Core compatibility set

| Component | Pinned version / artifact | Compatibility rationale |
|---|---|---|
| Apache Spark | **3.5.8** | Latest Spark 3.5 maintenance release; retains the broad, maintained Iceberg 3.5 integration and Scala 2.12 ecosystem. |
| Base image | `spark:3.5.8-scala2.12-java17-python3-ubuntu` | Docker Official Image, versioned tag, published for amd64 and arm64. The hardened local revision is `local/spark-platform:3.5.8-py3.10-r3`. |
| Scala | **2.12.18** / binary suffix `_2.12` | Spark 3.5.8's published parent POM selects 2.12.18. Every Spark connector uses `_2.12`. |
| Java | **17** | LTS JRE supported by the official Spark image; avoids depending on the host JRE in pods. |
| Python | **3.10.12** in Spark pods; **3.12.13** for host tests/scripts | The selected official Spark image contains Ubuntu's Python 3.10.12. The platform deliberately uses that one distribution rather than layering another Python. Pure host tooling is tested on the detected Python 3.12.13. |
| Spark Operator | **2.5.0**, Helm chart **2.5.0** | Current Kubeflow operator release; supports `v1beta2`, Kubernetes 1.16+, Spark applications and SparkConnect. Base image version does not constrain application image Spark version. |
| SparkApplication API | `sparkoperator.k8s.io/v1beta2` | Current operator API. CRDs are installed by the pinned operator chart and retained on ordinary uninstall. |
| SparkConnect API | `sparkoperator.k8s.io/v1alpha1` | Spark Operator 2.5.0 exposes Spark Connect separately as an alpha CRD; rendered resources are validated against that exact schema. |
| Spark Kafka connector | `spark-sql-kafka-0-10_2.12:3.5.8` and `spark-token-provider-kafka-0-10_2.12:3.5.8` | Exact Spark and Scala binary match. |
| Kafka client used by Spark | `kafka-clients:3.4.1`, `commons-pool2:2.11.1` | Exact dependencies declared by Spark 3.5.8's connector POM. Kafka protocol compatibility allows this client to consume from Kafka 4.2.0; 4.2-only client features are out of scope. |
| Apache Kafka broker | **4.2.0**, `apache/kafka:4.2.0` | Current stable Apache Kafka release, official multi-architecture image, single-node KRaft mode. |
| Apache Iceberg | `iceberg-spark-runtime-3.5_2.12:1.11.0` | Iceberg marks Spark 3.5 maintained and publishes this exact runtime artifact. Only the runtime JAR is added to avoid duplicate core/parquet classes. |
| Hadoop core in Spark | **3.3.4** | Spark 3.5.8's parent POM declares Hadoop 3.3.4. |
| S3A connector | `hadoop-aws:3.3.4` | Must exactly match Spark's Hadoop common/client version. |
| AWS SDK | `aws-java-sdk-bundle:1.12.262` | Version declared by the Hadoop 3.3.4 project POM. |
| JMX exporter | `jmx_prometheus_javaagent-1.6.0.jar`, SHA-256 `a95983fd96e865d2bcdf911cc500e7c82808c27ab9fd226bf96732b6c3d8c46e` | Current release asset is checksum-pinned and baked at image build; pods never download it. The 1.6.0 agent is not published under the legacy Maven artifact coordinate. |

The image build resolves these dependencies once and copies them into `/opt/spark/jars`. Runtime `--packages` and Ivy downloads are prohibited.

Revision `r2` removes the base image's unused embedded Derby 10.14.2.0 and ZooKeeper 3.6.3/Jute JARs after Trivy identified critical vulnerabilities. The implemented JSON/Kafka/S3A/Iceberg paths do not use them; embedded Hive-metastore and ZooKeeper-backed features require a separately reviewed image revision. Avro 1.7.7 metadata shaded inside Hadoop client runtime has a package-scoped exception expiring 2026-10-31 because this platform never accepts Avro schemas.

## Kubernetes and platform versions

| Component | Pinned version | Notes |
|---|---|---|
| kind | **0.31.0** | Supports Apple Silicon. |
| Kubernetes node | `kindest/node:v1.35.0@sha256:452d707d4862f52530247495d180205e029056831160e22870e37e3f6c1ac31f` | Digest is the exact image published in kind 0.31.0 release notes; supports amd64/arm64. |
| kubectl | Host **1.34.1** | One minor behind Kubernetes 1.35 and within the supported kubectl skew. Every cluster operation uses `--context kind-spark-local`. |
| Helm | **3.21.0** | Pinned Helm 3 release used by repository-local bootstrap; satisfies Airflow chart requirement >=3.19. |
| Trivy | **0.72.0** | Checksum-pinned repository-local scanner. The compromised 0.69.4 release and affected setup/action tags are deliberately not used. |
| Volcano | **1.15.0** | Current stable release selected for the full profile; its release explicitly adds Kubernetes 1.35 support. |
| SeaweedFS | **4.29**, `chrislusf/seaweedfs:4.29` | Maintained S3-compatible alternative with ARM64 releases. MinIO community source was archived on 2026-04-25 and is not selected. |
| Prometheus stack chart | `kube-prometheus-stack` **86.0.0** | Pins Prometheus Operator, Prometheus, Grafana, kube-state-metrics and node exporter through the chart lock. Standard uses a reduced values set; full enables Grafana. |
| Spark History Server | Spark **3.5.8** platform image | Runs the history server from the exact Spark runtime used by applications and reads `s3a://spark-event-logs`. |
| Airflow | **3.2.2**, official chart **1.22.0** | Full profile only. Chart 1.22.0 supports Kubernetes 1.30.13+ and Helm 3.19+. |
| Airflow Kubernetes provider | **10.19.0** | Current provider release; supports Airflow >=2.11 and Kubernetes Python client 35.x. Custom Airflow image bakes the provider. |
| Airflow SFTP provider | **5.8.1** | Security floor fixing CVE-2026-50203 inherited from the upstream Airflow image. SFTP is not used by this platform. |
| LiteLLM | **1.84.0** | Security floor fixing CVE-2026-35030, CVE-2026-42208, and CVE-2026-49468 inherited from the upstream Airflow image. LiteLLM is not used by this platform. |
| Spark Connect | Spark **3.5.8** / Operator `SparkConnect` `v1alpha1` CR | Same runtime, catalog, connector, RBAC and image compatibility as batch/streaming. Internal ClusterIP only. |

## Application and repository image tags

| Image | Immutable local tag |
|---|---|
| Shared Spark platform | `local/spark-platform:3.5.8-py3.10-r3` |
| Batch example | `local/spark-batch-example:1.0.2` |
| Kafka–Iceberg stream | `local/kafka-iceberg-stream:1.0.3` |
| Airflow with Kubernetes provider | `local/spark-airflow:3.2.2-r6` |

Local tags are never pushed. The loader streams a Docker image archive into the dedicated kind nodes' containerd stores; this is compatible with Docker 29's OCI indexes and avoids registry pulls. Application manifests use `imagePullPolicy: IfNotPresent`.

## Upgrade and CRD strategy

1. Update one compatibility row and its source first.
2. Re-resolve the image dependency tree and run duplicate-JAR validation.
3. Render every Helm profile and validate against the new CRD schema.
4. For Spark Operator upgrades, back up CR instances, inspect CRD diffs, apply the chart's CRD upgrade hook/server-side apply path, then upgrade the controller. Never delete CRDs while applications exist.
5. Re-run batch acceptance before Kafka, Iceberg, recovery, or optional components.
6. A Spark minor-line or Scala-binary change requires new Kafka and Iceberg artifacts and a new platform image revision.

## Primary sources

- [Apache Spark downloads and release lines](https://spark.apache.org/downloads)
- [Spark 3.5.8 Maven parent POM](https://repo.maven.apache.org/maven2/org/apache/spark/spark-parent_2.12/3.5.8/spark-parent_2.12-3.5.8.pom)
- [Spark Kafka connector 3.5.8 POM](https://repo.maven.apache.org/maven2/org/apache/spark/spark-sql-kafka-0-10_2.12/3.5.8/spark-sql-kafka-0-10_2.12-3.5.8.pom)
- [Spark Docker Official Image tags and architectures](https://hub.docker.com/_/spark)
- [Kubeflow Spark Operator releases](https://github.com/kubeflow/spark-operator/releases/tag/v2.5.0)
- [Iceberg multi-engine support matrix](https://iceberg.apache.org/multi-engine-support/)
- [Iceberg Spark getting started](https://iceberg.apache.org/docs/latest/spark-getting-started/)
- [Apache Hadoop 3.3.4 project POM](https://repo.maven.apache.org/maven2/org/apache/hadoop/hadoop-project/3.3.4/hadoop-project-3.3.4.pom)
- [Hadoop S3A compatibility rules](https://hadoop.apache.org/docs/r3.3.6/hadoop-aws/tools/hadoop-aws/index.html)
- [Apache Kafka downloads](https://kafka.apache.org/community/downloads/)
- [Apache Kafka official Docker image guidance](https://kafka.apache.org/42/getting-started/docker/)
- [kind 0.31.0 release and node-image digest](https://github.com/kubernetes-sigs/kind/releases/tag/v0.31.0)
- [Volcano 1.15.0 release](https://github.com/volcano-sh/volcano/releases/tag/v1.15.0)
- [JMX Exporter releases](https://github.com/prometheus/jmx_exporter/releases/tag/1.6.0)
- [kube-prometheus-stack releases](https://github.com/prometheus-community/helm-charts/releases/tag/kube-prometheus-stack-86.0.0)
- [Airflow Helm chart 1.22.0 documentation](https://airflow.apache.org/docs/helm-chart/1.22.0/index.html)
- [Airflow Kubernetes provider 10.19.0](https://airflow.apache.org/docs/apache-airflow-providers-cncf-kubernetes/stable/index.html)
- [MinIO archived community repository](https://github.com/minio/minio)
- [SeaweedFS 4.29 release](https://github.com/seaweedfs/seaweedfs/releases/tag/4.29)
- [Trivy 0.72.0 release](https://github.com/aquasecurity/trivy/releases/tag/v0.72.0)
- [Trivy March 2026 security advisory](https://github.com/aquasecurity/trivy/security/advisories/GHSA-69fq-xp46-6x23)
