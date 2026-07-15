import subprocess
from pathlib import Path


def main() -> int:
    script = Path(__file__).with_name("run-iceberg-query.sh")
    return subprocess.run([str(script)], check=False).returncode


if __name__ == "__main__":
    raise SystemExit(main())
