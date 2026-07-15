from collections import defaultdict
from collections.abc import Iterable


def aggregate_records(records: Iterable[tuple[int, str, int]]) -> list[dict[str, int | str]]:
    """Return the same deterministic status aggregation used by the Spark job."""
    totals: dict[str, list[int]] = defaultdict(lambda: [0, 0])
    for _, raw_status, score in records:
        status = raw_status.strip().upper()
        totals[status][0] += 1
        totals[status][1] += score
    return [
        {"status": status, "count": values[0], "total_score": values[1]}
        for status, values in sorted(totals.items())
    ]


SAMPLE_RECORDS = [
    (1, "active", 10),
    (2, " ACTIVE ", 20),
    (3, "inactive", 5),
    (4, "active", 30),
]
