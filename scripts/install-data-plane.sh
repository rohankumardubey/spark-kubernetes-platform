#!/usr/bin/env bash

set -Eeuo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=scripts/lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"

assert_local_context
for image in \
    "apache/kafka:${KAFKA_VERSION}" \
    "chrislusf/seaweedfs:${SEAWEEDFS_VERSION}" \
    "amazon/aws-cli:${AWS_CLI_VERSION}"; do
    load_docker_image_to_kind "${image}"
done
kube apply -f "${ROOT_DIR}/platform/quotas/data-platform.yaml"
"${SCRIPT_DIR}/create-local-secrets.sh"

kube apply -f "${ROOT_DIR}/platform/object-storage/seaweedfs.yaml"
kube -n data-platform rollout status statefulset/seaweedfs --timeout=5m
kube -n data-platform delete job object-storage-bootstrap --ignore-not-found --wait=true
kube apply -f "${ROOT_DIR}/platform/object-storage/bucket-job.yaml"
kube -n data-platform wait job/object-storage-bootstrap --for=condition=Complete --timeout=5m

kube apply -f "${ROOT_DIR}/platform/kafka/kafka.yaml"
kube -n data-platform rollout status statefulset/kafka --timeout=5m
kube -n data-platform delete job kafka-topic-bootstrap --ignore-not-found --wait=true
kube apply -f "${ROOT_DIR}/platform/kafka/topic-job.yaml"
kube -n data-platform wait job/kafka-topic-bootstrap --for=condition=Complete --timeout=5m

kube -n data-platform get pods,svc,pvc
log "Kafka, customer-events topic, SeaweedFS S3, and required buckets are ready"
