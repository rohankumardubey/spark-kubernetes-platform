from pyspark.sql import SparkSession

spark = SparkSession.builder.appName("spark-platform-smoke").master("local[1]").getOrCreate()
try:
    total = spark.range(1, 6).groupBy().sum("id").first()[0]
    if total != 15:
        raise RuntimeError(f"unexpected local Spark sum: {total}")
    print("SPARK_PLATFORM_SMOKE_OK sum=15")
finally:
    spark.stop()
