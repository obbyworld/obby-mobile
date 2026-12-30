#!/usr/bin/env python3
"""Format each Dart file right after an agent edits it."""

import json
import subprocess
import sys


def main() -> int:
    path = json.load(sys.stdin).get("tool_input", {}).get("file_path", "")
    if not path.endswith(".dart"):
        return 0
    result = subprocess.run(
        ["dart", "format", path], capture_output=True, text=True, timeout=30
    )
    if result.returncode != 0:
        print(result.stderr, file=sys.stderr)
        return 2
    return 0


if __name__ == "__main__":
    sys.exit(main())
