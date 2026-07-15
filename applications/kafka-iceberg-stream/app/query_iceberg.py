import json
import os

from pyspark.sql import SparkSession

spark = SparkSession.builder.appName("query-customer-events").getOrCreate()
table = os.environ.get("ICEBERG_TABLE", "local.customer.customer_events")
expected_minimum = int(os.environ.get("EXPECTED_MINIMUM_COUNT", "1"))
try:
    rows = spark.table(table).orderBy("event_id").collect()
    if len(rows) < expected_minimum:
        raise RuntimeError(f"expected at least {expected_minimum} rows, found {len(rows)}")
    print(f"ICEBERG_QUERY_COUNT={len(rows)}")
    print(
        "ICEBERG_QUERY_ROWS="
        + json.dumps([row.asDict(recursive=True) for row in rows], default=str, sort_keys=True)
    )
    snapshots = spark.sql(f"SELECT snapshot_id, committed_at, operation FROM {table}.snapshots")
    print(f"ICEBERG_SNAPSHOT_COUNT={snapshots.count()}")
finally:
    spark.stop()
