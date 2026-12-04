#!/usr/bin/env bash
# mac diff prints only the first 80 lines of the closure diff, and the reader
# must consume all input: head closes the pipe, and under pipefail the writer's
# SIGPIPE made a long diff exit 141 instead of drift (1). The fake nix emits
# more than the 64 KiB pipe buffer, so a reader that exits early really kills
# the writer. The pipeline is the one mac diff calls; the last check keeps the
# task calling it. [#37]
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
task=$here/../mise-tasks/mac/diff
# shellcheck disable=SC1091
. "$here/../mise-tasks/mac/_lib"

scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT

mkdir -p "$scratch/bin"
printf '#!/usr/bin/env bash\nseq 200000\n' >"$scratch/bin/nix"
chmod +x "$scratch/bin/nix"

fail() {
  printf 'FAIL %s: %s\n' "$1" "$2" >&2
  exit 1
}

status=0
out=$(PATH="$scratch/bin:$PATH" closure_diff next) || status=$?
[ "$status" -eq 0 ] || fail "long diff" "exit $status, want 0 (SIGPIPE)"

got=$(printf '%s\n' "$out" | wc -l | tr -d ' ')
[ "$got" -eq 80 ] || fail "line count" "$got lines, want 80"

first=$(printf '%s\n' "$out" | sed -n '1p')
last=$(printf '%s\n' "$out" | sed -n '$p')
if [ "$first" -ne 1 ] || [ "$last" -ne 80 ]; then
  fail "contents" "first $first last $last, want 1..80"
fi

# The pattern is literal: $next is the variable name in the task.
# shellcheck disable=SC2016
grep -q 'closure_diff "$next"' "$task" ||
  fail "call site" "mac diff does not call closure_diff"

printf 'ok mac diff truncation\n'
