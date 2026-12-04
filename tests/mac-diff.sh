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
cat >"$scratch/bin/nix" <<EOF
#!/usr/bin/env bash
printf '%s\n' "\$*" >"$scratch/nix-args"
seq 200000
EOF
chmod +x "$scratch/bin/nix"

fail() {
  printf 'FAIL %s: %s\n' "$1" "$2" >&2
  exit 1
}

status=0
out=$(NIX="$scratch/bin/nix" closure_diff next current-closure) || status=$?
[ "$status" -eq 0 ] || fail "long diff" "exit $status, want 0 (SIGPIPE)"

[ "$(cat "$scratch/nix-args")" = "store diff-closures current-closure next" ] ||
  fail "nix call" "got [$(cat "$scratch/nix-args")]"

got=$(printf '%s\n' "$out" | awk 'END { print NR }')
[ "$got" -eq 80 ] || fail "line count" "$got lines, want 80"

first=$(printf '%s\n' "$out" | sed -n '1p')
last=$(printf '%s\n' "$out" | sed -n '$p')
if [ "$first" -ne 1 ] || [ "$last" -ne 80 ]; then
  fail "contents" "first $first last $last, want 1..80"
fi

# The pattern allows ${next}/${current} as well as $next/$current.
# shellcheck disable=SC2016
grep -Eq 'closure_diff[[:space:]]+"?[$][{]?next[}]?"?[[:space:]]+"?[$][{]?current[}]?"?' "$task" ||
  fail "call site" "mac diff does not pass the current closure to closure_diff"

printf 'ok mac diff truncation\n'
