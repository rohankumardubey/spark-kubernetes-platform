import json
from dataclasses import dataclass
from datetime import datetime
from typing import Any


@dataclass(frozen=True)
class ValidationResult:
    event: dict[str, Any] | None
    error: str | None


def validate_json_event(raw_value: str) -> ValidationResult:
    """Validate a raw event without Spark so behavior can be unit tested."""
    try:
        value = json.loads(raw_value)
    except json.JSONDecodeError:
        return ValidationResult(None, "malformed_json")
    if not isinstance(value, dict):
        return ValidationResult(None, "event_is_not_an_object")

    for field in ("event_id", "event_type", "event_time", "customer_id"):
        if not isinstance(value.get(field), str) or not value[field].strip():
            return ValidationResult(value, f"missing_or_invalid_{field}")

    payload = value.get("payload")
    if not isinstance(payload, dict) or not isinstance(payload.get("status"), str):
        return ValidationResult(value, "missing_or_invalid_payload_status")

    try:
        parsed_time = datetime.fromisoformat(value["event_time"].replace("Z", "+00:00"))
    except ValueError:
        return ValidationResult(value, "invalid_event_time")
    if parsed_time.tzinfo is None:
        return ValidationResult(value, "event_time_requires_timezone")
    return ValidationResult(value, None)
