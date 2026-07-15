import json
import os

from logic import SAMPLE_RECORDS
from pyspark.sql import SparkSession
from pyspark.sql import functions as F
from pyspark.sql import types as T


def main() -> None:
    spark = SparkSession.builder.appName("spark-local-batch-example").getOrCreate()
    try:
        schema = T.StructType(
            [
                T.StructField("customer_id", T.IntegerType(), nullable=False),
                T.StructField("status", T.StringType(), nullable=False),
                T.StructField("score", T.IntegerType(), nullable=False),
            ]
        )
        source = spark.createDataFrame(SAMPLE_RECORDS, schema=schema)
        transformed = source.withColumn("status", F.upper(F.trim(F.col("status"))))
        aggregated = transformed.groupBy("status").agg(
            F.count("*").alias("count"),
            F.sum("score").alias("total_score"),
        )
        rows = [row.asDict(recursive=True) for row in aggregated.orderBy("status").collect()]
        expected = [
            {"status": "ACTIVE", "count": 3, "total_score": 60},
            {"status": "INACTIVE", "count": 1, "total_score": 5},
        ]
        if rows != expected:
            raise RuntimeError(f"unexpected aggregation: {rows}")

        output_path = os.environ.get("BATCH_OUTPUT_PATH", "/tmp/spark-output/batch-example")
        aggregated.orderBy("status").coalesce(1).write.mode("overwrite").json(output_path)
        print(f"BATCH_RESULT={json.dumps(rows, separators=(',', ':'), sort_keys=True)}")
        print(f"BATCH_OUTPUT_PATH={output_path}")
    finally:
        spark.stop()


if __name__ == "__main__":
    main()
