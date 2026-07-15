SHELL := /usr/bin/env bash
PROFILE ?= minimal
ROOT_DIR := $(CURDIR)
export PATH := $(ROOT_DIR)/.tools/bin:$(PATH)

.DEFAULT_GOAL := help

.PHONY: help detect bootstrap-tools check-prerequisites cluster install status validate test \
	port-forward stop-port-forward stop-workloads cleanup build-images image-test load-images \
	demo-all stop-all \
	install-operator deploy-batch validate-batch install-data-plane deploy-streaming produce-events \
	query-iceberg lint unit-test render schema-validate integration-test security-scan ci diagnostics \
	test-checkpoint-recovery test-executor-failure test-driver-failure test-resource-quota \
	test-volcano-scheduling validate-cluster test-new-checkpoint test-invalid-kafka \
	test-object-storage-interruption install-spark-connect validate-spark-connect test-airflow

.PHONY: check-image-platforms

help:
	@sed -n 's/^## //p' Makefile

## make detect                         Detect host, Docker, tools, and kubeconfig safely.
detect:
	@./scripts/detect-environment.sh

## make bootstrap-tools                Install pinned tools under .tools and .venv only.
bootstrap-tools:
	@./scripts/bootstrap-tools.sh

## make check-prerequisites PROFILE=x  Validate tools and resource budget.
check-prerequisites:
	@./scripts/check-prerequisites.sh "$(PROFILE)"

## make cluster PROFILE=x              Create only kind-spark-local.
cluster:
	@./kind/create-cluster.sh "$(PROFILE)"

## make validate-cluster               Validate node, DNS, and dynamic storage health.
validate-cluster:
	@./scripts/validate-cluster.sh

## make install PROFILE=x              Idempotently install a profile phase-by-phase.
install:
	@./scripts/install-all.sh "$(PROFILE)"

## make status                         Show redacted status for kind-spark-local.
status:
	@./scripts/status.sh

## make validate PROFILE=x             Validate the selected deployed profile.
validate:
	@./scripts/validate-all.sh "$(PROFILE)"

## make test PROFILE=x                 Run unit and deployed-profile tests.
test: unit-test
	@./scripts/integration-test.sh "$(PROFILE)"

## make port-forward PROFILE=x         Bind local UIs/APIs to 127.0.0.1.
port-forward:
	@./scripts/port-forward.sh "$(PROFILE)"

## make demo-all                      Run the complete full-profile demonstration.
demo-all:
	@./scripts/demo-all.sh

## make stop-all                      Stop project workloads/forwards; preserve platform data.
stop-all:
	@./scripts/stop-all.sh

stop-port-forward:
	@./scripts/stop-port-forward.sh

## make stop-workloads                 Suspend/delete only project Spark workloads.
stop-workloads:
	@./scripts/stop-workloads.sh

## make cleanup                        Delete only spark-local and project images.
cleanup:
	@./scripts/uninstall-all.sh

build-images:
	@./scripts/build-images.sh "$(PROFILE)"

check-image-platforms:
	@./scripts/check-image-platforms.sh

image-test:
	@./images/spark-platform/validate-image.sh

load-images:
	@./scripts/load-kind-images.sh "$(PROFILE)"

install-operator:
	@./scripts/install-operator.sh "$(PROFILE)"

deploy-batch:
	@./scripts/deploy-batch.sh "$(PROFILE)"

validate-batch:
	@./tests/integration/test-batch.sh

install-data-plane:
	@./scripts/install-data-plane.sh

deploy-streaming:
	@./scripts/deploy-streaming.sh "$(PROFILE)"

produce-events:
	@./scripts/run-producer.sh

query-iceberg:
	@./scripts/run-iceberg-query.sh

## make lint                           Run shell, Python, YAML, and Dockerfile lint.
lint:
	@./scripts/ci.sh lint

## make unit-test                      Run pure Python unit tests.
unit-test:
	@./scripts/ci.sh unit

## make render                         Render every Helm profile.
render:
	@./scripts/ci.sh render

## make schema-validate                Parse and schema-check Kubernetes YAML.
schema-validate:
	@./scripts/ci.sh schema

## make integration-test PROFILE=x     Run cluster integration tests.
integration-test:
	@./scripts/integration-test.sh "$(PROFILE)"

## make security-scan                  Scan sources, images when present, and secrets.
security-scan:
	@./scripts/ci.sh security

## make ci                             Run all cluster-independent CI gates.
ci:
	@./scripts/ci.sh all

diagnostics:
	@./scripts/collect-diagnostics.sh

test-checkpoint-recovery:
	@./scripts/test-checkpoint-recovery.sh

test-executor-failure:
	@./scripts/test-executor-failure.sh

test-driver-failure:
	@./scripts/test-driver-failure.sh

test-resource-quota:
	@./scripts/test-resource-quota.sh

test-volcano-scheduling:
	@./scripts/test-volcano-scheduling.sh

test-new-checkpoint:
	@./scripts/test-new-checkpoint.sh

test-invalid-kafka:
	@./scripts/test-invalid-kafka.sh

test-object-storage-interruption:
	@./scripts/test-object-storage-interruption.sh

install-spark-connect:
	@./scripts/install-spark-connect.sh

validate-spark-connect:
	@./scripts/validate-spark-connect.sh

test-airflow:
	@./scripts/test-airflow.sh
