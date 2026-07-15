#!/usr/bin/env bash

set -Eeuo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=scripts/lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"

assert_local_context
secret_dir="${ROOT_DIR}/.local/secrets"
env_file="${secret_dir}/object-storage.env"
config_file="${secret_dir}/seaweedfs-s3.json"
grafana_user_file="${secret_dir}/grafana-admin-user"
grafana_password_file="${secret_dir}/grafana-admin-password"
airflow_fernet_file="${secret_dir}/airflow-fernet-key"
airflow_jwt_file="${secret_dir}/airflow-jwt-secret"
airflow_api_file="${secret_dir}/airflow-api-secret-key"
airflow_postgres_file="${secret_dir}/airflow-postgres-password"
airflow_metadata_file="${secret_dir}/airflow-metadata-connection"
airflow_broker_file="${secret_dir}/airflow-broker-url"
airflow_ui_user_file="${secret_dir}/airflow-admin-user"
airflow_ui_password_file="${secret_dir}/airflow-admin-password"
mkdir -p "${secret_dir}"
chmod 0700 "${secret_dir}"

if [[ ! -f "${env_file}" ]]; then
    umask 077
    access_key=$(python3 -c 'import secrets; print("sparklocal" + secrets.token_hex(6))')
    secret_key=$(python3 -c 'import secrets; print(secrets.token_urlsafe(36))')
    printf 'AWS_ACCESS_KEY_ID=%s\nAWS_SECRET_ACCESS_KEY=%s\n' "${access_key}" "${secret_key}" >"${env_file}"
fi
chmod 0600 "${env_file}"

set -a
# shellcheck disable=SC1090
source "${env_file}"
set +a

umask 077
python3 - "${config_file}" <<'PY'
import json
import os
import sys

config = {
    "identities": [
        {
            "name": "spark-local",
            "credentials": [
                {
                    "accessKey": os.environ["AWS_ACCESS_KEY_ID"],
                    "secretKey": os.environ["AWS_SECRET_ACCESS_KEY"],
                }
            ],
            "actions": ["Admin", "Read", "Write", "List", "Tagging"],
        }
    ]
}
with open(sys.argv[1], "w", encoding="utf-8") as handle:
    json.dump(config, handle, separators=(",", ":"))
PY
chmod 0600 "${config_file}"

if [[ ! -f "${grafana_user_file}" ]]; then
    umask 077
    printf 'admin' >"${grafana_user_file}"
fi
if [[ ! -f "${grafana_password_file}" ]]; then
    umask 077
    python3 -c 'import secrets; print(secrets.token_urlsafe(28), end="")' >"${grafana_password_file}"
fi
chmod 0600 "${grafana_user_file}" "${grafana_password_file}"

if [[ ! -f "${airflow_fernet_file}" ]]; then
    umask 077
    python3 -c 'import base64,secrets; print(base64.urlsafe_b64encode(secrets.token_bytes(32)).decode(), end="")' >"${airflow_fernet_file}"
fi
for key_file in "${airflow_jwt_file}" "${airflow_api_file}"; do
    if [[ ! -f "${key_file}" ]]; then
        umask 077
        python3 -c 'import secrets; print(secrets.token_urlsafe(48), end="")' >"${key_file}"
    fi
done
chmod 0600 "${airflow_fernet_file}" "${airflow_jwt_file}" "${airflow_api_file}"

if [[ ! -f "${airflow_postgres_file}" ]]; then
    umask 077
    python3 -c 'import secrets; print(secrets.token_urlsafe(36), end="")' >"${airflow_postgres_file}"
fi
if [[ ! -f "${airflow_ui_user_file}" ]]; then
    umask 077
    printf 'admin' >"${airflow_ui_user_file}"
fi
if [[ ! -f "${airflow_ui_password_file}" ]]; then
    umask 077
    python3 -c 'import secrets; print(secrets.token_urlsafe(28), end="")' >"${airflow_ui_password_file}"
fi
chmod 0600 "${airflow_ui_user_file}" "${airflow_ui_password_file}"
python3 - "${airflow_postgres_file}" "${airflow_metadata_file}" <<'PY'
from pathlib import Path
from urllib.parse import quote
import sys

password = Path(sys.argv[1]).read_text(encoding="utf-8")
connection = (
    "postgresql://postgres:"
    + quote(password, safe="")
    + "@airflow-postgresql.airflow.svc.cluster.local:5432/postgres?sslmode=disable"
)
Path(sys.argv[2]).write_text(connection, encoding="utf-8")
PY
if [[ ! -f "${airflow_broker_file}" ]]; then
    umask 077
    printf 'redis://unused.local:6379/0' >"${airflow_broker_file}"
fi
chmod 0600 "${airflow_postgres_file}" "${airflow_metadata_file}" "${airflow_broker_file}"

for namespace in data-platform spark-batch spark-streaming monitoring spark-interactive; do
    if kube get namespace "${namespace}" >/dev/null 2>&1; then
        kube -n "${namespace}" create secret generic object-storage-credentials \
            --from-env-file="${env_file}" \
            --dry-run=client -o yaml | kube apply -f - >/dev/null
    fi
done

kube -n data-platform create secret generic seaweedfs-s3-config \
    --from-file=config.json="${config_file}" \
    --dry-run=client -o yaml | kube apply -f - >/dev/null

if kube get namespace monitoring >/dev/null 2>&1; then
    kube -n monitoring create secret generic grafana-admin-credentials \
        --from-file=admin-user="${grafana_user_file}" \
        --from-file=admin-password="${grafana_password_file}" \
        --dry-run=client -o yaml | kube apply -f - >/dev/null
fi

if kube get namespace airflow >/dev/null 2>&1; then
    kube -n airflow create secret generic airflow-fernet-key \
        --from-file=fernet-key="${airflow_fernet_file}" \
        --dry-run=client -o yaml | kube apply -f - >/dev/null
    kube -n airflow create secret generic airflow-jwt-secret \
        --from-file=jwt-secret="${airflow_jwt_file}" \
        --dry-run=client -o yaml | kube apply -f - >/dev/null
    kube -n airflow create secret generic airflow-api-secret-key \
        --from-file=api-secret-key="${airflow_api_file}" \
        --dry-run=client -o yaml | kube apply -f - >/dev/null
    kube -n airflow create secret generic airflow-postgresql \
        --from-file=postgres-password="${airflow_postgres_file}" \
        --from-file=password="${airflow_postgres_file}" \
        --from-file=replication-password="${airflow_postgres_file}" \
        --dry-run=client -o yaml | kube apply -f - >/dev/null
    kube -n airflow create secret generic airflow-metadata \
        --from-file=connection="${airflow_metadata_file}" \
        --dry-run=client -o yaml | kube apply -f - >/dev/null
    kube -n airflow create secret generic airflow-broker-url \
        --from-file=connection="${airflow_broker_file}" \
        --dry-run=client -o yaml | kube apply -f - >/dev/null
    kube -n airflow create secret generic airflow-ui-admin \
        --from-file=username="${airflow_ui_user_file}" \
        --from-file=password="${airflow_ui_password_file}" \
        --dry-run=client -o yaml | kube apply -f - >/dev/null
fi

log "Local-only credentials generated/reused and applied without printing values"
