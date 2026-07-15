#!/usr/bin/env bash

set -Eeuo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=scripts/lib/common.sh
source "${SCRIPT_DIR}/../../scripts/lib/common.sh"

image=${SPARK_PLATFORM_IMAGE}
docker image inspect "${image}" >/dev/null 2>&1 || die "Image does not exist locally: ${image}"

uid=$(docker run --rm "${image}" id -u)
[[ "${uid}" != 0 ]] || die "Spark platform image runs as root"

version_output=$(docker run --rm "${image}" /opt/spark/bin/spark-submit --version 2>&1)
grep -q "version ${SPARK_VERSION}" <<<"${version_output}"
grep -q 'Scala version 2\.12\.18' <<<"${version_output}"
java_output=$(docker run --rm "${image}" java -version 2>&1)
grep -q 'version "17\.' <<<"${java_output}"
python_output=$(docker run --rm "${image}" python3 --version 2>&1)
grep -q "Python ${PYTHON_VERSION}\." <<<"${python_output}"
docker run --rm "${image}" test -r /opt/spark/monitoring/prometheus.yaml

for jar in \
    "spark-sql-kafka-0-10_2.12-${SPARK_VERSION}.jar" \
    "spark-token-provider-kafka-0-10_2.12-${SPARK_VERSION}.jar" \
    "spark-connect_2.12-${SPARK_VERSION}.jar" \
    "kafka-clients-${KAFKA_CLIENT_VERSION}.jar" \
    "iceberg-spark-runtime-3.5_2.12-${ICEBERG_VERSION}.jar" \
    "hadoop-aws-${HADOOP_VERSION}.jar" \
    "aws-java-sdk-bundle-${AWS_SDK_BUNDLE_VERSION}.jar" \
    "jmx_prometheus_javaagent-${JMX_EXPORTER_VERSION}.jar"; do
    count=$(docker run --rm "${image}" /bin/bash -c "find /opt/spark/jars -maxdepth 1 -name '${jar}' | wc -l")
    [[ "${count//[[:space:]]/}" == 1 ]] || die "Required JAR ${jar} count is ${count}"
done

for pattern in \
    'spark-sql-kafka-0-10_2.12-*.jar' \
    'spark-token-provider-kafka-0-10_2.12-*.jar' \
    'spark-connect_2.12-*.jar' \
    'kafka-clients-*.jar' \
    'iceberg-spark-runtime-3.5_2.12-*.jar' \
    'hadoop-aws-*.jar' \
    'aws-java-sdk-bundle-*.jar' \
    'jmx_prometheus_javaagent-*.jar'; do
    count=$(docker run --rm "${image}" /bin/bash -c "find /opt/spark/jars -maxdepth 1 -name '${pattern}' | wc -l")
    [[ "${count//[[:space:]]/}" == 1 ]] || die "Conflicting JAR pattern ${pattern} count is ${count}"
done

for removed_jar in \
    'derby-*.jar' \
    'zookeeper-*.jar' \
    'zookeeper-jute-*.jar'; do
    count=$(docker run --rm "${image}" /bin/bash -c "find /opt/spark/jars -maxdepth 1 -name '${removed_jar}' | wc -l")
    [[ "${count//[[:space:]]/}" == 0 ]] || die "Unused vulnerable JAR pattern ${removed_jar} is still present"
done

docker run --rm "${image}" /bin/bash -c \
    "find /opt/spark/jars -maxdepth 1 \( -name 'iceberg-core-*.jar' -o -name 'hadoop-aws-*.jar' \) -print" |
    awk -v expected="hadoop-aws-${HADOOP_VERSION}.jar" '
        /iceberg-core-/ { bad=1 }
        /hadoop-aws-/ && $0 !~ expected { bad=1 }
        END { exit bad }
    '

smoke_output=$(docker run --rm "${image}" /opt/spark/bin/spark-submit --master 'local[1]' /opt/spark/tests/smoke.py 2>&1)
grep -q 'SPARK_PLATFORM_SMOKE_OK sum=15' <<<"${smoke_output}"

log "Spark platform image validation passed for ${image}"
