#!/usr/bin/env bash

set -Eeuo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=scripts/lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"

mode=${1:-all}
ensure_local_dirs

run_lint() {
    require_command shellcheck
    require_command shfmt
    require_command yamllint
    require_command ruff
    require_command mypy
    log "Running shell lint"
    # shellcheck disable=SC2046
    shellcheck $(rg --files -g '*.sh' -g '!**/.cache/**' -g '!**/.local/**' -g '!**/.tools/**')
    # shellcheck disable=SC2046
    shfmt -d -i 4 -ci $(rg --files -g '*.sh' -g '!**/.cache/**' -g '!**/.local/**' -g '!**/.tools/**')
    ruff check .
    ruff format --check .
    mypy \
        applications/batch_example \
        applications/kafka_iceberg_stream \
        scripts/list-s3.py \
        scripts/produce_events.py \
        scripts/validate_custom_resources.py \
        scripts/validate_rendered_security.py
    # shellcheck disable=SC2046
    yamllint $(rg --files -g '*.yaml' -g '*.yml' -g '!**/templates/**' -g '!**/.cache/**' -g '!**/.local/**' -g '!**/.tools/**' -g '!**/.venv/**')
    if rg --files -g 'Dockerfile*' | grep -q .; then
        while IFS= read -r dockerfile; do
            docker run --rm -i hadolint/hadolint:v2.14.0-debian hadolint - <"${dockerfile}"
        done < <(rg --files -g 'Dockerfile*')
    fi
}

run_unit() {
    require_command pytest
    pytest -m 'not integration'
}

run_render() {
    "${SCRIPT_DIR}/render-charts.sh"
}

run_schema() {
    "${SCRIPT_DIR}/schema-validate.sh"
}

run_security() {
    require_command gitleaks
    require_command trivy
    gitleaks detect --no-git --source "${ROOT_DIR}" --config "${ROOT_DIR}/.gitleaks.toml" --redact --verbose
    local report_dir="${ROOT_DIR}/.local/results/trivy"
    rm -rf "${report_dir}"
    mkdir -p "${report_dir}"
    trivy fs \
        --cache-dir "${ROOT_DIR}/.cache/trivy" \
        --skip-version-check \
        --scanners vuln,secret,misconfig \
        --misconfig-scanners dockerfile,kubernetes \
        --severity HIGH,CRITICAL \
        --ignore-unfixed \
        --skip-dirs .cache --skip-dirs .local --skip-dirs .tools --skip-dirs .venv \
        --skip-dirs 'platform/*/charts' \
        --format json --output "${report_dir}/filesystem.json" \
        "${ROOT_DIR}"

    local image report_name
    for image in "${SPARK_PLATFORM_IMAGE}" "${BATCH_IMAGE}" "${STREAMING_IMAGE}" "${AIRFLOW_IMAGE}"; do
        docker image inspect "${image}" >/dev/null 2>&1 || continue
        report_name=$(tr '/:' '__' <<<"${image}")
        trivy image \
            --cache-dir "${ROOT_DIR}/.cache/trivy" \
            --skip-version-check \
            --scanners vuln,secret \
            --severity HIGH,CRITICAL \
            --ignore-unfixed \
            --ignorefile "${ROOT_DIR}/.trivyignore.yaml" \
            --format json --output "${report_dir}/${report_name}.json" \
            "${image}"
    done

    python3 - "${report_dir}" <<'PY'
import json
from pathlib import Path
import sys

unapproved_critical = 0
for report in sorted(Path(sys.argv[1]).glob("*.json")):
    payload = json.loads(report.read_text(encoding="utf-8"))
    vulnerabilities = [
        finding
        for result in payload.get("Results", [])
        for finding in result.get("Vulnerabilities") or []
    ]
    misconfigurations = [
        finding
        for result in payload.get("Results", [])
        for finding in result.get("Misconfigurations") or []
    ]
    high = sum(finding.get("Severity") == "HIGH" for finding in vulnerabilities)
    critical = sum(finding.get("Severity") == "CRITICAL" for finding in vulnerabilities)
    unapproved_critical += critical
    print(
        f"TRIVY_REPORT={report.name} HIGH={high} CRITICAL={critical} "
        f"MISCONFIGURATIONS={len(misconfigurations)}"
    )
if unapproved_critical:
    raise SystemExit(f"Trivy found {unapproved_critical} unapproved CRITICAL vulnerabilities")
PY
}

case "${mode}" in
    lint) run_lint ;;
    unit) run_unit ;;
    render) run_render ;;
    schema) run_schema ;;
    security) run_security ;;
    all)
        run_lint
        run_unit
        run_render
        run_schema
        run_security
        ;;
    *) die "Unknown CI mode: ${mode}" ;;
esac

log "CI mode ${mode} passed"
