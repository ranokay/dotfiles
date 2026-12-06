#!/usr/bin/env bash
# `mac restore` pages the runbook one `##` section at a time. The pause must
# read the terminal, not the runbook: reading stdin inside the loop swallowed
# the first line of every later section and never paused. MAC_TTY stands in
# for the terminal with a file of answers.
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

fail() {
  printf 'FAIL %s: %s\n' "$1" "$2" >&2
  exit 1
}

mkdir -p "$work/dotfiles/docs"
printf '# Runbook\nintro\n## One\nfirst\n## Two\nsecond\n## Three\nthird\n' \
  >"$work/dotfiles/docs/runbook.md"
printf '\n\n' >"$work/answers"

out=$(MAC_DOTFILES="$work/dotfiles" MAC_TTY="$work/answers" \
  bash "$here/../mise-tasks/mac/restore" 2>"$work/err" </dev/null)
[ "$out" = "$(cat "$work/dotfiles/docs/runbook.md")" ] ||
  fail "paged" "printed lines differ from the runbook: [$out]"
prompts=$(grep -o 'Press Enter' "$work/err" | wc -l | tr -d ' ')
[ "$prompts" = 2 ] || fail "paged" "$prompts pauses, want 2 (one before each later section)"
printf 'ok paged\n'

# Without a terminal the runbook is printed whole, with no pause.
out=$(MAC_DOTFILES="$work/dotfiles" bash "$here/../mise-tasks/mac/restore" 2>"$work/err" </dev/null)
[ "$out" = "$(cat "$work/dotfiles/docs/runbook.md")" ] || fail "piped" "printed lines differ"
[ ! -s "$work/err" ] || fail "piped" "unexpected stderr: $(cat "$work/err")"
printf 'ok piped\n'
