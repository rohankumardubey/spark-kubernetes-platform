import argparse
import copy
import json
import sys
from collections.abc import Iterable
from datetime import UTC, datetime, timedelta
from typing import Any

from confluent_kafka import KafkaError, KafkaException, Producer

FIRST_EVENTS: list[dict[str, Any] | str] = [
    {
        "event_id": "evt-0001",
        "event_type": "customer_updated",
        "event_time": "2026-07-15T12:00:00Z",
        "customer_id": "customer-100",
        "payload": {"status": "ACTIVE"},
    },
    {
        "event_id": "evt-0002",
        "event_type": "customer_updated",
        "event_time": "2026-07-15T12:01:00Z",
        "customer_id": "customer-200",
        "payload": {"status": "INACTIVE"},
    },
    {
        "event_id": "evt-0001",
        "event_type": "customer_updated",
        "event_time": "2026-07-15T12:00:00Z",
        "customer_id": "customer-100",
        "payload": {"status": "ACTIVE"},
    },
    {
        "event_id": "evt-late-0001",
        "event_type": "customer_updated",
        "event_time": "2026-07-14T08:00:00Z",
        "customer_id": "customer-300",
        "payload": {"status": "ACTIVE"},
    },
    '{"event_id":"malformed"',
]

SECOND_EVENTS: list[dict[str, Any] | str] = [
    {
        "event_id": "evt-0003",
        "event_type": "customer_updated",
        "event_time": "2026-07-15T12:02:00Z",
        "customer_id": "customer-300",
        "payload": {"status": "ACTIVE"},
    },
    {
        "event_id": "evt-0004",
        "event_type": "customer_updated",
        "event_time": "2026-07-15T12:03:00Z",
        "customer_id": "customer-400",
        "payload": {"status": "PENDING"},
    },
]

INVALID_EVENTS: list[dict[str, Any] | str] = [
    '{"event_id":"failure-exercise-malformed"',
    {
        "event_id": "failure-exercise-missing-customer",
        "event_type": "customer_updated",
        "event_time": "2026-07-15T12:04:00Z",
        "payload": {"status": "ACTIVE"},
    },
]


EVENT_TIME_OFFSETS: dict[str, timedelta] = {
    "evt-0001": timedelta(),
    "evt-0002": timedelta(minutes=1),
    "evt-late-0001": timedelta(days=-1),
    "evt-0003": timedelta(minutes=2),
    "evt-0004": timedelta(minutes=3),
    "failure-exercise-missing-customer": timedelta(minutes=4),
}


def parse_base_time(value: str | None) -> datetime:
    if value is None:
        return datetime.now(UTC).replace(second=0, microsecond=0) - timedelta(minutes=5)
    parsed = datetime.fromisoformat(value.replace("Z", "+00:00"))
    if parsed.tzinfo is None:
        raise ValueError("--base-time must include a timezone")
    return parsed.astimezone(UTC)


def values(dataset: str, base_time: datetime) -> Iterable[dict[str, Any] | str]:
    if dataset == "first":
        selected = FIRST_EVENTS
    elif dataset == "second":
        selected = SECOND_EVENTS
    elif dataset == "invalid":
        selected = INVALID_EVENTS
    else:
        selected = [*FIRST_EVENTS, *SECOND_EVENTS]

    materialized = copy.deepcopy(selected)
    for event in materialized:
        if isinstance(event, dict):
            offset = EVENT_TIME_OFFSETS[str(event["event_id"])]
            event["event_time"] = (base_time + offset).isoformat().replace("+00:00", "Z")
    return materialized


def main() -> int:
    parser = argparse.ArgumentParser(description="Produce deterministic Spark local test events")
    parser.add_argument("--bootstrap-servers", default="127.0.0.1:9094")
    parser.add_argument("--topic", default="customer-events")
    parser.add_argument("--dataset", choices=("first", "second", "invalid", "all"), default="all")
    parser.add_argument(
        "--base-time",
        help="UTC ISO-8601 anchor; defaults to five minutes before this run",
    )
    args = parser.parse_args()
    try:
        base_time = parse_base_time(args.base_time)
    except ValueError as exc:
        parser.error(str(exc))

    delivered = 0
    failures: list[str] = []

    def delivery(error: KafkaError | None, message: Any) -> None:
        nonlocal delivered
        if error is not None:
            failures.append(str(error))
            return
        delivered += 1
        print(
            f"delivered topic={message.topic()} partition={message.partition()} "
            f"offset={message.offset()}"
        )

    producer = Producer(
        {
            "bootstrap.servers": args.bootstrap_servers,
            "client.id": "spark-local-deterministic-producer",
            "enable.idempotence": True,
            "acks": "all",
        }
    )
    try:
        for index, event in enumerate(values(args.dataset, base_time)):
            payload = event if isinstance(event, str) else json.dumps(event, separators=(",", ":"))
            key = f"sample-{args.dataset}-{index:04d}"
            producer.produce(args.topic, key=key, value=payload, on_delivery=delivery)
            producer.poll(0)
        remaining = producer.flush(30)
        if remaining:
            failures.append(f"{remaining} messages were not delivered before timeout")
    except KafkaException as exc:
        failures.append(str(exc))

    if failures:
        print("producer failed: " + "; ".join(failures), file=sys.stderr)
        return 1
    print(f"PRODUCER_DELIVERED={delivered} DATASET={args.dataset}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
