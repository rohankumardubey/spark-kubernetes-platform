import json
import os
import signal
from collections.abc import Callable
from typing import Any

from pyspark.sql import DataFrame, SparkSession, Window
from pyspark.sql import functions as F
from pyspark.sql import types as T
from pyspark.sql.streaming import StreamingQuery

ACTIVE_QUERY: StreamingQuery | None = None


def structured_log(event: str, **fields: Any) -> None:
    print(json.dumps({"event": event, **fields}, separators=(",", ":"), sort_keys=True), flush=True)


def required_environment() -> dict[str, str]:
    required = (
        "KAFKA_BOOTSTRAP_SERVERS",
        "KAFKA_TOPIC",
        "CHECKPOINT_PATH",
        "ICEBERG_WAREHOUSE",
        "DLQ_PATH",
        "S3_ENDPOINT",
        "AWS_ACCESS_KEY_ID",
        "AWS_SECRET_ACCESS_KEY",
    )
    missing = [name for name in required if not os.environ.get(name)]
    if missing:
        raise RuntimeError(f"missing required environment variables: {','.join(sorted(missing))}")
    return {name: os.environ[name] for name in required}


def event_schema() -> T.StructType:
    return T.StructType(
        [
            T.StructField("event_id", T.StringType(), nullable=True),
            T.StructField("event_type", T.StringType(), nullable=True),
            T.StructField("event_time", T.StringType(), nullable=True),
            T.StructField("customer_id", T.StringType(), nullable=True),
            T.StructField(
                "payload",
                T.StructType([T.StructField("status", T.StringType(), nullable=True)]),
                nullable=True,
            ),
        ]
    )


def transform_kafka_records(source: DataFrame, max_event_delay_seconds: int) -> DataFrame:
    parsed = source.select(
        F.col("topic").alias("source_topic"),
        F.col("partition").cast("int").alias("source_partition"),
        F.col("offset").cast("long").alias("source_offset"),
        F.col("timestamp").alias("kafka_timestamp"),
        F.col("value").cast("string").alias("raw_value"),
    ).withColumn("parsed", F.from_json(F.col("raw_value"), event_schema()))

    enriched = parsed.select(
        "raw_value",
        "source_topic",
        "source_partition",
        "source_offset",
        "kafka_timestamp",
        F.col("parsed.event_id").alias("event_id"),
        F.col("parsed.event_type").alias("event_type"),
        F.to_timestamp(F.col("parsed.event_time")).alias("event_time"),
        F.col("parsed.customer_id").alias("customer_id"),
        F.upper(F.trim(F.col("parsed.payload.status"))).alias("status"),
        F.current_timestamp().alias("ingestion_time"),
        F.col("parsed").isNull().alias("is_malformed_json"),
    )
    too_late = F.unix_timestamp("kafka_timestamp") - F.unix_timestamp("event_time") > F.lit(
        max_event_delay_seconds
    )
    validation_error = (
        F.when(F.col("is_malformed_json"), F.lit("malformed_json"))
        .when(
            F.col("event_id").isNull() | (F.length(F.trim("event_id")) == 0),
            F.lit("missing_event_id"),
        )
        .when(F.col("event_type").isNull(), F.lit("missing_event_type"))
        .when(F.col("event_time").isNull(), F.lit("invalid_event_time"))
        .when(F.col("customer_id").isNull(), F.lit("missing_customer_id"))
        .when(F.col("status").isNull(), F.lit("missing_payload_status"))
        .when(too_late, F.lit("late_beyond_watermark"))
    )
    return (
        enriched.withColumn("validation_error", validation_error)
        .withColumn("_watermark_time", F.coalesce("event_time", "kafka_timestamp"))
        .drop("is_malformed_json")
    )


def create_batch_processor(table: str, dlq_path: str) -> Callable[[DataFrame, int], None]:
    def process(batch: DataFrame, batch_id: int) -> None:
        batch_spark = batch.sparkSession
        batch.persist()
        try:
            input_count = batch.count()
            invalid = batch.filter(F.col("validation_error").isNotNull())
            invalid_count = invalid.count()
            if invalid_count:
                (
                    invalid.select(
                        "raw_value",
                        "validation_error",
                        "source_topic",
                        "source_partition",
                        "source_offset",
                        "kafka_timestamp",
                        "ingestion_time",
                    )
                    .write.mode("overwrite")
                    .json(f"{dlq_path.rstrip('/')}/batch_id={batch_id:020d}")
                )

            valid_raw = batch.filter(F.col("validation_error").isNull())
            valid_raw_count = valid_raw.count()
            distinct_count = valid_raw.select("event_id").distinct().count()
            duplicate_count = valid_raw_count - distinct_count
            highest_offsets = {
                str(row["source_partition"]): row["highest_offset"]
                for row in batch.groupBy("source_partition")
                .agg(F.max("source_offset").alias("highest_offset"))
                .collect()
            }
            order = Window.partitionBy("event_id").orderBy("source_partition", "source_offset")
            valid = (
                valid_raw.withColumn("_row_number", F.row_number().over(order))
                .filter(F.col("_row_number") == 1)
                .drop("_row_number", "validation_error", "raw_value", "_watermark_time")
            )

            batch_spark.sql("CREATE NAMESPACE IF NOT EXISTS local.customer")
            batch_spark.sql(
                f"""
                CREATE TABLE IF NOT EXISTS {table} (
                    event_id STRING NOT NULL,
                    event_type STRING NOT NULL,
                    event_time TIMESTAMP NOT NULL,
                    customer_id STRING NOT NULL,
                    status STRING NOT NULL,
                    ingestion_time TIMESTAMP NOT NULL,
                    source_topic STRING NOT NULL,
                    source_partition INT NOT NULL,
                    source_offset BIGINT NOT NULL,
                    kafka_timestamp TIMESTAMP NOT NULL
                ) USING iceberg
                PARTITIONED BY (days(event_time))
                """
            )
            if distinct_count:
                valid.createOrReplaceTempView("customer_events_micro_batch")
                batch_spark.sql(
                    f"""
                    MERGE INTO {table} target
                    USING customer_events_micro_batch source
                    ON target.event_id = source.event_id
                    WHEN NOT MATCHED THEN INSERT *
                    """
                )

            total_table_count = batch_spark.table(table).count()
            structured_log(
                "stream_batch_progress",
                batch_id=batch_id,
                input_records=input_count,
                valid_records=distinct_count,
                invalid_records=invalid_count,
                duplicate_records=duplicate_count,
                highest_offsets=highest_offsets,
                table_records=total_table_count,
            )
        except Exception as exc:
            structured_log("stream_batch_failure", batch_id=batch_id, error_type=type(exc).__name__)
            raise
        finally:
            batch.unpersist()

    return process


def stop_query(signum: int, _frame: Any) -> None:
    structured_log("signal_received", signal=signum)
    if ACTIVE_QUERY is not None and ACTIVE_QUERY.isActive:
        ACTIVE_QUERY.stop()


def main() -> None:
    global ACTIVE_QUERY
    env = required_environment()
    trigger_interval = os.environ.get("TRIGGER_INTERVAL", "10 seconds")
    max_offsets = os.environ.get("MAX_OFFSETS_PER_TRIGGER", "1000")
    starting_offsets = os.environ.get("KAFKA_STARTING_OFFSETS", "earliest")
    watermark_delay = os.environ.get("WATERMARK_DELAY", "2 hours")
    max_event_delay_seconds = int(os.environ.get("MAX_EVENT_DELAY_SECONDS", "7200"))
    table = os.environ.get("ICEBERG_TABLE", "local.customer.customer_events")

    spark = SparkSession.builder.appName("kafka-iceberg-customer-events").getOrCreate()
    spark.sparkContext.setLogLevel(os.environ.get("LOG_LEVEL", "WARN"))
    signal.signal(signal.SIGTERM, stop_query)
    signal.signal(signal.SIGINT, stop_query)

    structured_log(
        "stream_starting",
        topic=env["KAFKA_TOPIC"],
        table=table,
        checkpoint=env["CHECKPOINT_PATH"],
        trigger=trigger_interval,
        max_offsets_per_trigger=int(max_offsets),
    )
    try:
        kafka = (
            spark.readStream.format("kafka")
            .option("kafka.bootstrap.servers", env["KAFKA_BOOTSTRAP_SERVERS"])
            .option("subscribe", env["KAFKA_TOPIC"])
            .option("startingOffsets", starting_offsets)
            .option("failOnDataLoss", "false")
            .option("maxOffsetsPerTrigger", max_offsets)
            .load()
        )
        transformed = transform_kafka_records(kafka, max_event_delay_seconds).withWatermark(
            "_watermark_time", watermark_delay
        )
        ACTIVE_QUERY = (
            transformed.writeStream.queryName("customer-events-main")
            .outputMode("append")
            .option("checkpointLocation", env["CHECKPOINT_PATH"])
            .trigger(processingTime=trigger_interval)
            .foreachBatch(create_batch_processor(table, env["DLQ_PATH"]))
            .start()
        )
        ACTIVE_QUERY.awaitTermination()
    finally:
        if ACTIVE_QUERY is not None and ACTIVE_QUERY.isActive:
            ACTIVE_QUERY.stop()
        spark.stop()
        structured_log("stream_stopped")


if __name__ == "__main__":
    main()
