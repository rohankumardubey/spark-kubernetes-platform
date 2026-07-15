from applications.batch_example.app.logic import SAMPLE_RECORDS, aggregate_records


def test_aggregate_records_is_deterministic() -> None:
    assert aggregate_records(SAMPLE_RECORDS) == [
        {"status": "ACTIVE", "count": 3, "total_score": 60},
        {"status": "INACTIVE", "count": 1, "total_score": 5},
    ]


def test_aggregate_records_accepts_an_iterator() -> None:
    assert aggregate_records(iter([(7, " active ", 4)])) == [
        {"status": "ACTIVE", "count": 1, "total_score": 4}
    ]
