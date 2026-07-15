#!/usr/bin/env python3
"""Enforce local-only and immutable safety invariants on rendered objects."""

from __future__ import annotations

import argparse
from pathlib import Path
from typing import Any

import yaml


def documents(path: Path) -> list[dict[str, Any]]:
    with path.open(encoding="utf-8") as handle:
        return [doc for doc in yaml.safe_load_all(handle) if isinstance(doc, dict)]


def walk(value: Any, trail: tuple[str, ...] = ()) -> list[tuple[tuple[str, ...], Any]]:
    found: list[tuple[tuple[str, ...], Any]] = [(trail, value)]
    if isinstance(value, dict):
        for key, child in value.items():
            found.extend(walk(child, (*trail, str(key))))
    elif isinstance(value, list):
        for index, child in enumerate(value):
            found.extend(walk(child, (*trail, str(index))))
    return found


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("rendered", type=Path)
    args = parser.parse_args()
    errors: list[str] = []
    checked = 0
    for path in sorted(args.rendered.glob("*.yaml")):
        for document in documents(path):
            if document.get("kind") == "CustomResourceDefinition":
                continue
            checked += 1
            name = document.get("metadata", {}).get("name", "unnamed")
            prefix = f"{path.name}:{document.get('kind')}/{name}"
            kind = document.get("kind")
            if kind == "Service" and document.get("spec", {}).get("type", "ClusterIP") in {
                "NodePort",
                "LoadBalancer",
            }:
                errors.append(f"{prefix}: public service type is forbidden")
            if kind == "Ingress":
                errors.append(f"{prefix}: Ingress is forbidden")
            if kind == "Secret" and (document.get("data") or document.get("stringData")):
                errors.append(f"{prefix}: rendered literal Secret data is forbidden")
            for trail, value in walk(document):
                key = trail[-1] if trail else ""
                if key in {"hostNetwork", "hostPID", "hostIPC"} and value is True:
                    errors.append(f"{prefix}: {'.'.join(trail)}=true is forbidden")
                if key == "hostPort" and isinstance(value, int) and value > 0:
                    errors.append(f"{prefix}: hostPort is forbidden")
                if (
                    key == "image"
                    and isinstance(value, str)
                    and (
                        value.endswith(":latest")
                        or (":" not in value.rsplit("/", 1)[-1] and "@" not in value)
                    )
                ):
                    errors.append(f"{prefix}: mutable or untagged image {value}")
    if errors:
        raise SystemExit("\n".join(errors))
    print(f"RENDERED_SECURITY_OBJECTS_VALIDATED={checked}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
