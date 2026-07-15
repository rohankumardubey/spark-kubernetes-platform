from pyspark.sql import SparkSession

spark = SparkSession.builder.appName("validate-iceberg-s3a").getOrCreate()
table = "local.validation.round_trip"
try:
    spark.sql("CREATE NAMESPACE IF NOT EXISTS local.validation")
    spark.sql(f"DROP TABLE IF EXISTS {table}")
    spark.sql(f"CREATE TABLE {table} (id BIGINT, value STRING) USING iceberg")
    spark.sql(f"INSERT INTO {table} VALUES (1, 'one'), (2, 'two'), (3, 'three')")
    count = spark.table(table).count()
    if count != 3:
        raise RuntimeError(f"expected Iceberg count 3, found {count}")
    print("ICEBERG_VALIDATION_COUNT=3")
    spark.sql(f"SELECT snapshot_id, committed_at, operation FROM {table}.snapshots").show(
        truncate=False
    )
finally:
    spark.stop()
