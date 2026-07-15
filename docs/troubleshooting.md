# Troubleshooting

Start with `./scripts/assert-local-context.sh`, `make status`, and `make diagnostics`. Every command below is read-only or scoped to `--context kind-spark-local`. Never copy a diagnostic command to another context without deliberate review.

## Driver running with no executors

- **Symptoms:** driver is Running, zero executor pods register, or the Spark UI shows repeated executor loss.
- **Likely causes:** namespace quota, insufficient node capacity, wrong service account, Volcano PodGroup admission, or an executor image failure.
- **Diagnostics:** `kubectl --context kind-spark-local -n spark-streaming get pods,events --sort-by=.metadata.creationTimestamp`; `kubectl --context kind-spark-local -n spark-streaming auth can-i create pods --as=system:serviceaccount:spark-streaming:spark-streaming-driver`; inspect driver logs for scheduler messages.
- **Resolution:** restore committed quota, free profile capacity, correct RBAC/image, or inspect the PodGroup condition. Do not grant cluster-admin.
- **Prevention:** use explicit requests, validated namespace Roles, profile memory floors, and the preflight acceptance test.

## ImagePullBackOff

- **Symptoms:** pod waits with `ErrImagePull` or `ImagePullBackOff`.
- **Likely causes:** local image was not loaded into every kind node, tag mismatch, incompatible architecture, or an unreachable external registry.
- **Diagnostics:** `kubectl --context kind-spark-local -n <namespace> describe pod <pod>`; `docker image inspect <image>`; `docker exec spark-local-control-plane crictl images`.
- **Resolution:** run `make build-images PROFILE=<profile>` and `make load-images PROFILE=<profile>`; retain `IfNotPresent` for local tags.
- **Prevention:** immutable identical tags in values/config and an ARM64/AMD64 manifest check before deployment.

## RBAC permission errors

- **Symptoms:** driver log contains `Forbidden`; executors or services are never created.
- **Likely causes:** wrong service account, missing RoleBinding, or a new Spark behavior needs an unmodeled verb.
- **Diagnostics:** `kubectl --context kind-spark-local -n <namespace> auth can-i --list --as=system:serviceaccount:<namespace>:<driver-sa>` and inspect the exact forbidden API/resource/verb.
- **Resolution:** update only the namespace Role with the exact needed verb/resource and rerun schema/lint tests.
- **Prevention:** one driver service account per workload class and no shared ClusterRoleBinding.

## ResourceQuota rejection

- **Symptoms:** `exceeded quota` events, executor creation failures, or a SparkApplication stalls.
- **Likely causes:** total namespace request/limit/pod/service use would exceed `ResourceQuota`.
- **Diagnostics:** `kubectl --context kind-spark-local -n <namespace> describe resourcequota`; `kubectl --context kind-spark-local -n <namespace> get pods -o custom-columns=NAME:.metadata.name,CPU:.spec.containers[*].resources.requests.cpu,MEM:.spec.containers[*].resources.requests.memory`.
- **Resolution:** stop unused project workloads or adjust the committed profile quota after capacity review.
- **Prevention:** distinguish total `ResourceQuota` from per-container `LimitRange`; set all Spark requests explicitly.

## Volcano PodGroup waiting

- **Symptoms:** PodGroup stays Pending/Inqueue and no partial driver/executor fleet starts.
- **Likely causes:** queue capability or cluster idle resources are below the explicit gang minimum.
- **Diagnostics:** `kubectl --context kind-spark-local -n <namespace> describe podgroup <name>`; `kubectl --context kind-spark-local describe queue <queue>`; inspect Volcano scheduler events/logs.
- **Resolution:** free or increase reviewed queue capacity, or lower the explicit useful fleet size—never derive it by parsing memory strings.
- **Prevention:** calculate driver request plus minimum useful executor requests and run the normal scheduler before Volcano.

## Python worker OOM

- **Symptoms:** executors exit 137, Python workers disconnect, or `Memory Overhead Exceeded` appears.
- **Likely causes:** Python/Arrow/native allocations exceed executor memory overhead, large rows, or unbounded per-partition state.
- **Diagnostics:** describe executor termination, compare container working set and JVM heap, inspect skew and partition sizes.
- **Resolution:** increase `executor.memoryOverhead`, reduce partition size, avoid `collect`/large pandas UDF batches, and repartition skewed data.
- **Prevention:** explicit overhead, bounded fixtures/offsets, memory dashboards, and representative payload tests.

## Driver OOM

- **Symptoms:** driver exits 137, operator retries, UI/log collection disappears.
- **Likely causes:** `collect()` on large data, oversized query plan/state metadata, too many task results, or low overhead.
- **Diagnostics:** `kubectl --context kind-spark-local -n <namespace> describe pod <driver>`; previous driver logs; driver memory Prometheus series.
- **Resolution:** remove unbounded driver collection, reduce result size, increase reviewed driver memory/overhead, and restart from the compatible checkpoint.
- **Prevention:** deterministic bounded actions, explicit limits, and driver heap/working-set alerts.

## Kafka connection errors

- **Symptoms:** `UnknownHostException`, bootstrap timeout, broker disconnect, or no input rows.
- **Likely causes:** Kafka not Ready, wrong listener/advertised address, missing topic, or accidental host address inside a pod.
- **Diagnostics:** `kubectl --context kind-spark-local -n data-platform get pod kafka-0`; execute `kafka-topics.sh --bootstrap-server kafka:9092 --describe`; resolve `kafka.data-platform.svc.cluster.local` from a pod.
- **Resolution:** restore the StatefulSet/topic Job and use internal port 9092 from Spark; reserve port 9094 for the temporary host forward.
- **Prevention:** separate internal and host listeners and run readiness/topic checks before the producer.

## Iceberg JAR conflicts

- **Symptoms:** serialization errors, method linkage errors, wrong table format behavior, or multiple Iceberg runtime JARs.
- **Likely causes:** an extra `--packages`, application-bundled Iceberg dependencies, or a Spark/Scala mismatch.
- **Diagnostics:** run `images/spark-platform/validate-image.sh`; list `/opt/spark/jars/*iceberg*`; inspect `spark.jars` and the driver classpath.
- **Resolution:** remove runtime downloads/extra JARs and rebuild only `iceberg-spark-runtime-3.5_2.12:1.11.0` into the platform image.
- **Prevention:** one dependency POM, immutable image revision, and duplicate-JAR smoke tests.

## NoSuchMethodError

- **Symptoms:** JVM fails after class loading with a missing method signature.
- **Likely causes:** binary-incompatible duplicate Hadoop, AWS SDK, Kafka, Iceberg, Scala, Jackson, Guava, or Netty libraries.
- **Diagnostics:** identify the class in the stack trace; list duplicate base names in `/opt/spark/jars`; compare against `COMPATIBILITY_MATRIX.md` and Maven dependency POMs.
- **Resolution:** remove the conflicting JAR and rebuild with the exact matrix; never patch a running pod classpath.
- **Prevention:** use `spark:3.5.8` dependencies, Hadoop AWS 3.3.4, AWS bundle 1.12.262, and exact `_2.12` artifacts.

## ClassNotFoundException

- **Symptoms:** Spark cannot load Kafka source, Iceberg catalog/extensions, S3A filesystem, or the JMX agent.
- **Likely causes:** required JAR missing, wrong Scala suffix, incorrect class name/path, or stale local image in kind.
- **Diagnostics:** image validation; `kind load` status; inspect the driver image ID and `/opt/spark/jars`.
- **Resolution:** rebuild/load the pinned platform and application images, then recreate the SparkApplication.
- **Prevention:** no pod-time Ivy downloads and exact required-JAR count assertions.

## S3A credential errors

- **Symptoms:** 403/SignatureDoesNotMatch, no credential provider, or access denied to a bucket.
- **Likely causes:** Secret absent from workload namespace, environment-provider mismatch, stale SeaweedFS config, wrong endpoint/path-style setting, or clock skew.
- **Diagnostics:** verify only Secret names/keys (not values), pod environment references, SeaweedFS readiness/logs, UTC time, and `fs.s3a.*` config.
- **Resolution:** rerun `scripts/create-local-secrets.sh`, restart affected pods, and keep `EnvironmentVariableCredentialsProvider`, internal endpoint, path-style, and HTTP settings aligned.
- **Prevention:** generate once, apply by `secretKeyRef`, never place literal credentials in Helm or logs.

## Checkpoint incompatibility

- **Symptoms:** query fails during recovery with state/schema/operator mismatch errors.
- **Likely causes:** changed stateful query topology, schema, source count, watermark/state store, or incompatible Spark upgrade.
- **Diagnostics:** compare deployed image/config with the checkpoint owner annotation and previous query logs; inspect checkpoint metadata read-only.
- **Resolution:** revert to the compatible query to drain/migrate, or deliberately choose a new checkpoint and accept replay/start-position semantics.
- **Prevention:** version query/checkpoint contracts and never reuse one path concurrently.

## Wrong Kafka restart position

- **Symptoms:** historical replay, missing expected records, or `startingOffsets` seems ignored.
- **Likely causes:** existing checkpoint overrides starting offsets, a new checkpoint evaluates `earliest/latest`, or Kafka retention removed old offsets.
- **Diagnostics:** inspect progress `startOffset/endOffset`, checkpoint path annotation, and topic earliest/latest offsets.
- **Resolution:** use the intended checkpoint; for a new logical query explicitly select the starting offset and rely on idempotent table keys.
- **Prevention:** same-checkpoint and new-checkpoint exercises plus unique checkpoint ownership checks.

## Spark Operator CRD mismatch

- **Symptoms:** `no matches for kind`, rejected fields, conversion errors, or controller decode failures.
- **Likely causes:** controller/chart/CRD versions differ or a CR uses the wrong API (`SparkApplication` is `v1beta2`; `SparkConnect` is `v1alpha1`).
- **Diagnostics:** `kubectl --context kind-spark-local get crd sparkapplications.sparkoperator.k8s.io sparkconnects.sparkoperator.k8s.io -o yaml`; compare served/storage versions with rendered CRs.
- **Resolution:** follow the documented pinned chart CRD upgrade strategy; do not delete CRDs while instances exist.
- **Prevention:** `make schema-validate` validates rendered Spark CRs against the 2.5.0 CRDs.

## Webhook failures

- **Symptoms:** Spark CR admission times out, reports no endpoints, or TLS validation fails.
- **Likely causes:** webhook pod unavailable, Service/endpoints mismatch, expired/generated certificate issue, or NetworkPolicy/CNI interference.
- **Diagnostics:** `kubectl --context kind-spark-local -n spark-operator get deployment,pod,service,endpoints`; inspect webhook logs and `ValidatingWebhookConfiguration` service reference.
- **Resolution:** reconcile the pinned operator Helm release, wait for endpoint readiness, and inspect certificate hook Jobs before resubmitting.
- **Prevention:** operator validation requires controller, webhook deployment, and webhook endpoints before batch submission.

## Spark History Server missing applications

- **Symptoms:** completed job absent from `http://127.0.0.1:18080`.
- **Likely causes:** event logging disabled, S3 event-log directory mismatch, credentials absent, application still running without rolling log, or History Server has not refreshed.
- **Diagnostics:** inspect driver `spark.eventLog.*`; `./scripts/inspect-s3-prefix.sh spark-event-logs '' 1`; History Server logs and `/api/v1/applications` over the loopback forward.
- **Resolution:** align all jobs and History Server on `s3a://spark-event-logs`, restore credentials/storage, complete the job, and wait for refresh.
- **Prevention:** event-log config in standard/full values, same Spark runtime image, and monitoring validation checks both S3 objects and the History API.
