# NetworkPolicy status

kind's default `kindnet` CNI does not enforce Kubernetes NetworkPolicy. The
policy in this directory therefore documents and validates intended traffic but
is not installed by `make install`. ClusterIP-only services and loopback-only
port forwarding remain the local exposure boundary.

To exercise enforcement, create a separate `spark-local` configuration with a
supported CNI, verify DNS/API/operator callbacks, then explicitly apply the
intent policy with `kubectl --context kind-spark-local apply -f ...`. Do not
apply a default-deny policy until all required operator, API server, DNS, Kafka,
S3, monitoring, and driver/executor paths are covered.

