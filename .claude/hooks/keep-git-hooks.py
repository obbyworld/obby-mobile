#!/usr/bin/env python3
"""Stop an agent from committing around the git hooks, which hold the review gate."""

import json
import re
import sys

BYPASSES = (
    r"\bgit\b[^;&|\n]*\bcommit\b[^;&|\n]*(\s--no-verify\b|\s-[a-zA-Z]*n[a-zA-Z]*(\s|$))",
    r"\bcore\.hooksPath\b",
    r"\breviewed-tree\b",
)

QUOTED = r"'[^']*'|\"[^\"]*\""


def main() -> int:
    command = json.load(sys.stdin).get("tool_input", {}).get("command", "")
    unquoted = re.sub(QUOTED, '""', command)
    if any(re.search(pattern, unquoted) for pattern in BYPASSES):
        print(
            "Blocked: this skips the git hooks. Run /review-change, then commit normally.",
            file=sys.stderr,
        )
        return 2
    return 0


if __name__ == "__main__":
    sys.exit(main())
