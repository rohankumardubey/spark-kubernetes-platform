#!/usr/bin/env bash

set -Eeuo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=scripts/lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"

require_command kubeconform
require_command python3
render_dir="${ROOT_DIR}/.cache/rendered"
crd_dir="${ROOT_DIR}/.cache/crds"
mkdir -p "${crd_dir}"
[[ -d "${render_dir}" ]] || "${SCRIPT_DIR}/render-charts.sh"

crd_file="${crd_dir}/spark-operator-${SPARK_OPERATOR_VERSION}.yaml"
if [[ ! -s "${crd_file}" ]]; then
    curl -fsSL \
        "https://raw.githubusercontent.com/kubeflow/spark-operator/v${SPARK_OPERATOR_VERSION}/charts/spark-operator-chart/crds/sparkoperator.k8s.io_sparkapplications.yaml" \
        -o "${crd_file}"
    curl -fsSL \
        "https://raw.githubusercontent.com/kubeflow/spark-operator/v${SPARK_OPERATOR_VERSION}/charts/spark-operator-chart/crds/sparkoperator.k8s.io_sparkconnects.yaml" \
        >>"${crd_file}"
fi

python3 - "${ROOT_DIR}" <<'PY'
from pathlib import Path
import sys
import yaml

root = Path(sys.argv[1])
paths = [*root.glob("kind/*.yaml"), *root.glob("platform/**/*.yaml")]
paths = [p for p in paths if "templates" not in p.parts and "charts" not in p.parts and not p.name.startswith("values") and p.name != "Chart.yaml"]
for path in sorted(paths):
    try:
        list(yaml.safe_load_all(path.read_text(encoding="utf-8")))
    except yaml.YAMLError as exc:
        raise SystemExit(f"YAML parse failure in {path}: {exc}") from exc
print(f"RAW_YAML_FILES_PARSED={len(paths)}")
PY

while IFS= read -r rendered; do
    kubeconform -strict -summary -ignore-missing-schemas \
        -kubernetes-version "${KUBERNETES_VERSION}" "${rendered}"
done < <(find "${render_dir}" -type f -name '*.yaml' -print | sort)

python3 "${SCRIPT_DIR}/validate_custom_resources.py" --crds "${crd_file}" "${render_dir}"
log "Native Kubernetes schemas and pinned Spark custom-resource schemas passed"
