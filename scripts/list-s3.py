import argparse
import os

import boto3


def main() -> int:
    parser = argparse.ArgumentParser(
        description="List a local S3 prefix without printing credentials"
    )
    parser.add_argument("--endpoint", default="http://127.0.0.1:8333")
    parser.add_argument("--bucket", required=True)
    parser.add_argument("--prefix", default="")
    parser.add_argument("--minimum", type=int, default=1)
    args = parser.parse_args()

    client = boto3.client(
        "s3",
        endpoint_url=args.endpoint,
        aws_access_key_id=os.environ["AWS_ACCESS_KEY_ID"],
        aws_secret_access_key=os.environ["AWS_SECRET_ACCESS_KEY"],
        region_name="us-east-1",
    )
    response = client.list_objects_v2(Bucket=args.bucket, Prefix=args.prefix)
    keys = sorted(item["Key"] for item in response.get("Contents", []))
    for key in keys:
        print(key)
    if len(keys) < args.minimum:
        raise RuntimeError(
            f"expected at least {args.minimum} objects in "
            f"s3://{args.bucket}/{args.prefix}; found {len(keys)}"
        )
    print(f"S3_OBJECT_COUNT={len(keys)}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
