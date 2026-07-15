# Operations runbook

## Safety preflight

Every script calls the same guard:

```bash
./scripts/assert-local-context.sh
kubectl --context kind-spark-local cluster-info
```

The guard requires both the `kind-spark-local` context and a kind cluster named `spark-local`, and rejects a non-loopback Kubernetes API endpoint. Do not replace it with a current-context assumption.

## Start or reconcile

```bash
make install PROFILE=minimal
```

`install` is the restart/reconcile command as well as the first-install command. Existing cluster, Helm releases, RBAC, quotas, and images are reused or upgraded idempotently. For standard/full, use the same profile previously installed; `.local/installed-profile` records the last successful selection.

## Health checks

```bash
make status
make validate PROFILE=minimal
kubectl --context kind-spark-local -n spark-operator get deployments,pods,endpoints
kubectl --context kind-spark-local get sparkapplications --all-namespaces
```

For standard:

```bash
kubectl --context kind-spark-local -n data-platform get statefulsets,pods,pvc,services,jobs
kubectl --context kind-spark-local -n spark-streaming logs \
  -l sparkoperator.k8s.io/app-name=kafka-iceberg-stream -c spark-kubernetes-driver --tail=100
./scripts/validate-storage.sh
./scripts/validate-monitoring.sh standard
```

## Kafka and Iceberg

Inspect the internal topic from the broker:

```bash
kubectl --context kind-spark-local -n data-platform exec kafka-0 -- \
  /opt/kafka/bin/kafka-topics.sh --bootstrap-server kafka:9092 --describe --topic customer-events
```

Produce the deterministic fixtures and query Iceberg:

```bash
DATASET=first ./scripts/run-producer.sh
DATASET=second ./scripts/run-producer.sh
./scripts/run-iceberg-query.sh
./scripts/inspect-s3-prefix.sh warehouse iceberg 1
```

The producer opens a temporary `127.0.0.1` port forward and closes it with a trap.

## Checkpoint ownership

Never deploy two live queries with the same checkpoint. `deploy-streaming.sh` checks annotations on other SparkApplications before submission. To intentionally select a new logical query:

```bash
CHECKPOINT_PATH=s3a://spark-checkpoints/customer-events/experiment-01 \
  ./scripts/deploy-streaming.sh standard
```

Stop the existing release first. Changing query state shape, schema, source count, or some Spark versions can make an old checkpoint incompatible.

## Port forwards

```bash
make port-forward PROFILE=standard
make stop-port-forward
```

PID files live under `.local/run`; logs live under `.local/logs`. All forwards specify `--address 127.0.0.1`.

## Operator and CRD upgrades

1. Back up Spark custom resources from only `kind-spark-local`.
2. Compare the new upstream CRDs to the pinned chart CRDs.
3. Update `COMPATIBILITY_MATRIX.md`, `config/versions.env`, chart dependency, and lock together.
4. Run `make render`, `make schema-validate`, and minimal batch acceptance.
5. Allow the chart CRD upgrade hook to apply additive/schema-safe updates before the controller.

Ordinary Helm uninstall does not delete Spark CRDs. Cluster cleanup deletes them only because the entire dedicated kind cluster is deleted.

## Evidence and diagnostics

```bash
make diagnostics
```

The archive includes context, nodes, namespaces, Spark CRs, pods, descriptions, recent events, quotas, Volcano objects, data/monitoring status, and bounded logs. A redaction filter removes common credential patterns. Archives are Git-ignored; still inspect an archive before sharing it.

## Stop and clean

```bash
make stop-all       # stop project workloads and forwards; preserve platform data
make stop-workloads  # preserve data-plane and PVCs
make cleanup         # delete spark-local and exact project images
```

Cleanup does not remove `.local/secrets` or `.local/results`. This prevents an automated command from silently destroying local evidence or credentials that a recreated persistent environment might still need.
