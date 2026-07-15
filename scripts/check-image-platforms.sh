#!/usr/bin/env bash

set -Eeuo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=scripts/lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"

require_command docker
require_command jq
[[ -d "${ROOT_DIR}/.cache/rendered" ]] || "${SCRIPT_DIR}/render-charts.sh"
target_arch=$(docker version --format '{{.Server.Arch}}')

mapfile_name="${ROOT_DIR}/.cache/external-images.txt"
python3 - "${ROOT_DIR}" >"${mapfile_name}" <<'PY'
from pathlib import Path
import sys
from typing import Any

import yaml


def walk(value: Any):
    if isinstance(value, dict):
        for key, child in value.items():
            if key == "image" and isinstance(child, str):
                yield child
            yield from walk(child)
    elif isinstance(value, list):
        for child in value:
            yield from walk(child)


root = Path(sys.argv[1])
images = {
    "amazon/aws-cli:2.34.4",
    "apache/kafka:4.2.0",
    "spark:3.5.8-scala2.12-java17-python3-ubuntu",
    "maven:3.9.12-eclipse-temurin-17",
    "apache/airflow:3.2.2-python3.12",
    "busybox:1.37.0",
    "chrislusf/seaweedfs:4.29",
    "kindest/node:v1.35.0@sha256:452d707d4862f52530247495d180205e029056831160e22870e37e3f6c1ac31f",
}
for path in (root / ".cache" / "rendered").glob("*.yaml"):
    for document in yaml.safe_load_all(path.read_text(encoding="utf-8")):
        images.update(image for image in walk(document) if not image.startswith("local/"))
print("\n".join(sorted(images)))
PY

while IFS= read -r image; do
    [[ -n "${image}" ]] || continue
    manifest=$(docker buildx imagetools inspect --format '{{json .Manifest}}' "${image}")
    if jq -e --arg arch "${target_arch}" \
        '.manifests[]?.platform | select(.os == "linux" and .architecture == $arch)' \
        <<<"${manifest}" >/dev/null; then
        log "linux/${target_arch} available: ${image}"
    else
        die "Image does not publish linux/${target_arch}: ${image}"
    fi
done <"${mapfile_name}"

log "All multi-platform external images publish linux/${target_arch}"
