#!/usr/bin/env bash
# mac status reads the lock age from the committer time of the last commit
# that touched flake.lock, not the file mtime: a checkout or `git restore`
# resets the mtime. A dirty lock is 0 days old; a missing lock, a repository
# with no commit touching the lock, a machine without git, and a directory
# that is not a repository are JSON null. The real task runs against fixtures
# through MAC_DOTFILES, so the machine's own checkout is never read. [#37]
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
task=$here/../mise-tasks/mac/status
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT

# status also sizes /nix/store; the lock age is the only field under test, so
# a stub keeps the check from walking the real store.
stub=$scratch/bin
mkdir -p "$stub"
printf '#!/usr/bin/env bash\nprintf "0B\\n"\n' >"$stub/du"
chmod +x "$stub/du"

fail() {
  printf 'FAIL %s: %s\n' "$1" "$2" >&2
  exit 1
}

lock_age() { # bin-prefix dotfiles
  local out status=0
  out=$(PATH="$1:$PATH" MAC_DOTFILES="$2" usage_json=true bash "$task") || status=$?
  [ "$status" -eq 0 ] || fail "task" "exit $status, want 0"
  printf '%s\n' "$out" | jq -c '.flake_lock_age_days'
}

expect() { # name want bin-prefix dotfiles
  local got
  got=$(lock_age "$3" "$4")
  [ "$got" = "$2" ] || fail "$1" "age $got, want $2"
}

repo=$scratch/repo
mkdir -p "$repo"
git -C "$repo" init -q
printf '{}\n' >"$repo/flake.lock"
git -C "$repo" add flake.lock
stamp=$(($(date +%s) - 3 * 86400))
GIT_AUTHOR_DATE="@$stamp +0000" GIT_COMMITTER_DATE="@$stamp +0000" \
  git -C "$repo" -c user.name=test -c user.email=test@example.com \
    -c commit.gpgsign=false commit -q -m lock

expect "committed" 3 "$stub" "$repo"

# A touched file is still three days old: the age is the commit's, not the
# mtime's.
touch "$repo/flake.lock"
expect "touched" 3 "$stub" "$repo"

printf '{"nodes":{}}\n' >"$repo/flake.lock"
expect "dirty" 0 "$stub" "$repo"

# A missing lock, a checkout that never committed the lock, and a directory
# that is not a repository are JSON null.
missing=$scratch/missing
mkdir -p "$missing"
git -C "$missing" init -q
expect "missing lock" null "$stub" "$missing"

never=$scratch/never
mkdir -p "$never"
git -C "$never" init -q
printf 'flake.lock\n' >"$never/.git/info/exclude"
printf '{}\n' >"$never/flake.lock"
# An unrelated commit proves the log is filtered to flake.lock: without the
# pathspec, its age would come from this commit instead of staying null.
printf 'unrelated\n' >"$never/other"
git -C "$never" add other
git -C "$never" -c user.name=test -c user.email=test@example.com \
  -c commit.gpgsign=false commit -q -m other
expect "no commit touches the lock" null "$stub" "$never"

plain=$scratch/plain
mkdir -p "$plain"
printf '{}\n' >"$plain/flake.lock"
expect "not a repository" null "$stub" "$plain"

# A machine without git: a git that exits 127, ahead of the real one.
nogit=$scratch/nogit
mkdir -p "$nogit"
printf '#!/usr/bin/env bash\nexit 127\n' >"$nogit/git"
chmod +x "$nogit/git"
expect "no git" null "$nogit:$stub" "$repo"

printf 'ok mac status lock age\n'
