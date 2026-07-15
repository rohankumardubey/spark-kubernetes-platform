#!/usr/bin/env python3
"""Validate rendered Spark custom resources against the pinned operator CRDs."""

from __future__ import annotations

import argparse
from pathlib import Path
from typing import Any

import jsonschema
import yaml


def load_documents(path: Path) -> list[dict[str, Any]]:
    with path.open(encoding="utf-8") as handle:
        return [doc for doc in yaml.safe_load_all(handle) if isinstance(doc, dict)]


def schemas(crd_path: Path) -> dict[tuple[str, str], dict[str, Any]]:
    result: dict[tuple[str, str], dict[str, Any]] = {}
    for crd in load_documents(crd_path):
        if crd.get("kind") != "CustomResourceDefinition":
            continue
        group = crd["spec"]["group"]
        kind = crd["spec"]["names"]["kind"]
        for version in crd["spec"]["versions"]:
            result[(f"{group}/{version['name']}", kind)] = version["schema"]["openAPIV3Schema"]
    return result


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--crds", type=Path, required=True)
    parser.add_argument("rendered", type=Path)
    args = parser.parse_args()
    schema_map = schemas(args.crds)
    checked = 0
    errors: list[str] = []
    for path in sorted(args.rendered.glob("*.yaml")):
        for index, document in enumerate(load_documents(path), start=1):
            key = (str(document.get("apiVersion")), str(document.get("kind")))
            if key not in schema_map:
                continue
            try:
                jsonschema.Draft202012Validator(schema_map[key]).validate(document)
                checked += 1
            except jsonschema.ValidationError as exc:
                errors.append(f"{path.name} document {index}: {exc.message}")
    if errors:
        raise SystemExit("\n".join(errors))
    if checked == 0:
        raise SystemExit("no Spark custom resources were found to validate")
    print(f"SPARK_CUSTOM_RESOURCES_VALIDATED={checked}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
