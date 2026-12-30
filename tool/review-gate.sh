#!/usr/bin/env bash
# Ties a review to the exact staged tree, so an edit made after the review needs a new one.
set -euo pipefail

approved_file="$(git rev-parse --absolute-git-dir)/reviewed-tree"

case "${1:-}" in
  approve)
    if ! git diff --quiet || [[ -n "$(git ls-files --others --exclude-standard)" ]]; then
      echo "Stage or remove every change first, so the approval covers all of it." >&2
      exit 1
    fi
    git write-tree >"$approved_file"
    echo "Approved tree $(cat "$approved_file")"
    ;;
  check)
    if [[ ! -f "$approved_file" || "$(cat "$approved_file")" != "$(git write-tree)" ]]; then
      echo "Commit blocked: this tree has no review. Run /review-change first." >&2
      exit 1
    fi
    ;;
  *)
    echo "usage: $0 approve|check" >&2
    exit 64
    ;;
esac
