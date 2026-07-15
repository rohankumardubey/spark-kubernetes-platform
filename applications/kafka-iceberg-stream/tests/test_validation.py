import json

from applications.kafka_iceberg_stream.app.validation import validate_json_event


def valid_event() -> dict[str, object]:
    return {
        "event_id": "evt-0001",
        "event_type": "customer_updated",
        "event_time": "2026-07-15T12:00:00Z",
        "customer_id": "customer-100",
        "payload": {"status": "ACTIVE"},
    }


def test_valid_event() -> None:
    result = validate_json_event(json.dumps(valid_event()))
    assert result.error is None
    assert result.event == valid_event()


def test_malformed_json() -> None:
    assert validate_json_event('{"event_id":').error == "malformed_json"


def test_missing_event_id() -> None:
    event = valid_event()
    event.pop("event_id")
    assert validate_json_event(json.dumps(event)).error == "missing_or_invalid_event_id"


def test_event_time_requires_timezone() -> None:
    event = valid_event()
    event["event_time"] = "2026-07-15T12:00:00"
    assert validate_json_event(json.dumps(event)).error == "event_time_requires_timezone"


def test_payload_status_is_required() -> None:
    event = valid_event()
    event["payload"] = {}
    assert validate_json_event(json.dumps(event)).error == "missing_or_invalid_payload_status"
