# Failure exercises

Run exercises only after `make validate PROFILE=standard` passes. Full-only Volcano requires `make validate PROFILE=full`. Each script rejects every context except `kind-spark-local` and stores evidence under ignored `.local/results/`.

## Executor failure

```bash
make test-executor-failure
```

The script records the executor UID and logs, deletes one executor, and waits for a different Ready executor. Expected: the driver remains active and asks Kubernetes for replacement capacity.

## Driver failure

```bash
make test-driver-failure
```

The running streaming driver is deleted. Expected: the operator observes termination and applies `restartPolicy: Always`; a new driver starts from the same checkpoint. The script captures CR state and pre-delete logs.

## ResourceQuota rejection

```bash
make test-resource-quota
```

The namespace CPU hard limit is temporarily set equal to current use and an executor is deleted. Its replacement should be rejected with a quota event. A trap restores the committed `3 CPU / 5 GiB request` budget, then the script waits for a Ready executor. Do not interrupt the trap with `kill -9`; if that happens, restore with:

```bash
kubectl --context kind-spark-local apply -f platform/quotas/spark-streaming.yaml
```

## Same-checkpoint recovery

```bash
make test-checkpoint-recovery
```

The test processes dataset one, records progress/counts, uninstalls the stream, recreates it with `.../main`, produces dataset two, and requires exactly two new event IDs. Results are in `.local/results/checkpoint-recovery.json`.

## New checkpoint

```bash
make test-new-checkpoint
```

The primary query is stopped before the educational query starts at `.../education-new`. Historical Kafka offsets are reconsidered, demonstrating a new logical query. Iceberg `MERGE` must keep the final table count unchanged. The cleanup trap restores the main query.

## Invalid Kafka data

```bash
make test-invalid-kafka
```

Two deterministic invalid payloads are produced. The next batch must report two invalid records and the dead-letter prefix must remain readable.

## Object-store interruption

```bash
make test-object-storage-interruption
```

SeaweedFS scales to zero, invalid Kafka data creates a pending sink operation, and the driver must report a batch failure. The script scales storage back to one, waits for rollout, reconciles the stream, observes a new successful batch, and revalidates Iceberg. A trap restores storage if the exercise exits early.

## Volcano gang admission

```bash
make test-volcano-scheduling
```

The full-profile test lowers `spark-standard` capacity below an explicit 3-CPU PodGroup minimum. No gang pod may run. It then raises capacity, requires the batch application to complete, and restores the committed queue and quota. This proves local admission behavior, not physical HA.

## Post-exercise health

```bash
make validate PROFILE=standard
make status
```

An exercise is not a pass unless restoration and these relevant health checks succeed.
