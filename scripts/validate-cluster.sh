#!/usr/bin/env bash

set -Eeuo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=scripts/lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"

assert_local_context
validation_namespace=spark-local-validation

cleanup() {
    kube delete namespace "${validation_namespace}" --ignore-not-found --wait=false >/dev/null 2>&1 || true
}
trap cleanup EXIT

kube wait node --all --for=condition=Ready --timeout=120s
load_docker_image_to_kind busybox:1.37.0

kube apply -f - <<'YAML'
apiVersion: v1
kind: Namespace
metadata:
  name: spark-local-validation
  labels:
    app.kubernetes.io/part-of: spark-local
---
apiVersion: v1
kind: PersistentVolumeClaim
metadata:
  name: storage-smoke
  namespace: spark-local-validation
spec:
  accessModes:
    - ReadWriteOnce
  resources:
    requests:
      storage: 64Mi
---
apiVersion: v1
kind: Pod
metadata:
  name: cluster-smoke
  namespace: spark-local-validation
spec:
  restartPolicy: Never
  automountServiceAccountToken: false
  securityContext:
    runAsNonRoot: true
    runAsUser: 65532
    runAsGroup: 65532
    fsGroup: 65532
    seccompProfile:
      type: RuntimeDefault
  containers:
    - name: smoke
      image: busybox:1.37.0
      imagePullPolicy: IfNotPresent
      command:
        - /bin/sh
        - -ec
      args:
        - nslookup kubernetes.default.svc.cluster.local; echo storage-ok > /data/result
      securityContext:
        allowPrivilegeEscalation: false
        capabilities:
          drop:
            - ALL
      resources:
        requests:
          cpu: 10m
          memory: 16Mi
        limits:
          cpu: 100m
          memory: 64Mi
      volumeMounts:
        - name: storage
          mountPath: /data
  volumes:
    - name: storage
      persistentVolumeClaim:
        claimName: storage-smoke
YAML

kube -n "${validation_namespace}" wait pod/cluster-smoke --for=jsonpath='{.status.phase}'=Succeeded --timeout=120s
logs=$(kube -n "${validation_namespace}" logs pod/cluster-smoke)
printf '%s\n' "${logs}"
grep -q 'kubernetes.default.svc.cluster.local' <<<"${logs}" || die "DNS smoke test did not resolve Kubernetes service"
kube -n "${validation_namespace}" get pvc/storage-smoke -o jsonpath='{.status.phase}' | grep -qx Bound || die "Storage smoke PVC did not bind"
log "Cluster, DNS, and storage validation passed"
