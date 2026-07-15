from datetime import UTC, datetime

import pytest

from scripts.produce_events import parse_base_time, values


def test_relative_event_times_keep_outcomes_deterministic() -> None:
    base = datetime(2030, 1, 2, 12, tzinfo=UTC)
    events = list(values("first", base))

    assert events[0]["event_time"] == "2030-01-02T12:00:00Z"
    assert events[0] == events[2]
    assert events[3]["event_time"] == "2030-01-01T12:00:00Z"
    assert events[4] == '{"event_id":"malformed"'


def test_explicit_base_time_requires_timezone() -> None:
    with pytest.raises(ValueError, match="timezone"):
        parse_base_time("2030-01-02T12:00:00")
