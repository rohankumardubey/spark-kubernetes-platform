# Getting started

## 1. Inspect without changing the machine

```bash
make detect
```

Confirm the Docker architecture is `arm64` or `amd64`, the engine is reachable, and the reported Docker memory meets the selected profile. The detector reads the kubeconfig but does not mutate any context.

## 2. Bootstrap repository-local tools

```bash
make bootstrap-tools
make ci
```

Pinned binaries go to `.tools/bin` and Python packages to `.venv`; neither command uses `sudo` or changes global packages. Docker is used for pinned Hadolint. Trivy is optional and is reported as skipped when absent.

## 3. Install one phase-ordered profile

```bash
make install PROFILE=minimal
```

Use `standard` only with at least 12 GiB assigned to Docker, or `full` with at least 20 GiB. The cluster is always named `spark-local`; its context is always `kind-spark-local`. Existing unrelated clusters are neither selected nor changed.

To run phases manually for learning:

```bash
make cluster PROFILE=minimal
make validate-cluster
./scripts/apply-platform-base.sh minimal
make build-images PROFILE=minimal
make load-images PROFILE=minimal
make install-operator PROFILE=minimal
make deploy-batch PROFILE=minimal
make validate-batch
```

Do not install the data plane until batch acceptance passes.

## 4. Standard data flow

```bash
./scripts/install-data-plane.sh
./scripts/validate-storage.sh
./scripts/install-monitoring.sh standard
./scripts/deploy-streaming.sh standard
DATASET=first ./scripts/run-producer.sh
./scripts/run-iceberg-query.sh
```

Credentials are generated once and reused from `.local/secrets`. Never copy them into a chart, command line, issue, or log.

## 5. Validate and inspect

```bash
make validate PROFILE=minimal
make status
make diagnostics
```

All runtime claims require live CR, pod, log, data, or endpoint evidence. Rendered YAML proves structure only.
