#!/usr/bin/env python3
"""Small localhost-only Spark Connect client for the full profile."""

from __future__ import annotations

import os

from pyspark.sql import SparkSession


def main() -> None:
    remote = os.environ.get("SPARK_REMOTE", "sc://127.0.0.1:15002")
    spark = SparkSession.builder.remote(remote).appName("local-connect-client").getOrCreate()
    try:
        rows = spark.sql(
            "SELECT event_id, customer_id, event_time, source_partition, source_offset "
            "FROM local.customer.customer_events ORDER BY event_id LIMIT 20"
        ).collect()
        print(f"SPARK_CONNECT_ROW_COUNT={len(rows)}")
        for row in rows:
            print(row.asDict(recursive=True))
    finally:
        spark.stop()


if __name__ == "__main__":
    main()
