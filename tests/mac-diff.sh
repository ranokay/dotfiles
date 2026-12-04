#!/usr/bin/env bash
# mac diff prints only the first 80 lines of the closure diff, and the reader
# must consume all input: head closes the pipe, and under pipefail the writer's
# SIGPIPE made a long diff exit 141 instead of drift (1). The input here is
# larger than the 64 KiB pipe buffer, so a reader that exits early really kills
# the writer. The test calls the task's own helper so the two cannot drift.
# [#37]
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
# shellcheck disable=SC1091
. "$here/../mise-tasks/mac/_lib"

fail() {
  printf 'FAIL %s: %s\n' "$1" "$2" >&2
  exit 1
}

status=0
out=$(seq 200000 | closure_diff_head) || status=$?
[ "$status" -eq 0 ] || fail "long diff" "exit $status, want 0 (SIGPIPE)"

got=$(printf '%s\n' "$out" | wc -l | tr -d ' ')
[ "$got" -eq 80 ] || fail "line count" "$got lines, want 80"

first=$(printf '%s\n' "$out" | sed -n '1p')
last=$(printf '%s\n' "$out" | sed -n '$p')
if [ "$first" -ne 1 ] || [ "$last" -ne 80 ]; then
  fail "contents" "first $first last $last, want 1..80"
fi

printf 'ok mac diff truncation\n'
