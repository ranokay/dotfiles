#!/usr/bin/env bash
# mac status reads the lock age from the committer time of the last commit
# that touched flake.lock, not the file mtime: a checkout, rebase or
# `git restore` resets the mtime. A dirty lock is 0 days old; a machine
# without git, or a directory that is not a repository, is JSON null. The
# real task runs against fixtures through MAC_DOTFILES, so the machine's own
# checkout is never read. [#37]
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
  PATH="$1:$PATH" MAC_DOTFILES="$2" usage_json=true bash "$task" |
    jq -c '.flake_lock_age_days'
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

got=$(lock_age "$stub" "$repo")
[ "$got" = 3 ] || fail "committed" "age $got, want 3"

# A touched file is still three days old: the age is the commit's, not the
# mtime's.
touch "$repo/flake.lock"
got=$(lock_age "$stub" "$repo")
[ "$got" = 3 ] || fail "touched" "age $got, want 3"

printf '{"nodes":{}}\n' >"$repo/flake.lock"
got=$(lock_age "$stub" "$repo")
[ "$got" = 0 ] || fail "dirty" "age $got, want 0"

plain=$scratch/plain
mkdir -p "$plain"
printf '{}\n' >"$plain/flake.lock"
got=$(lock_age "$stub" "$plain")
[ "$got" = null ] || fail "not a repository" "age $got, want null"

# A machine without git: a git that exits 127, ahead of the real one.
nogit=$scratch/nogit
mkdir -p "$nogit"
printf '#!/usr/bin/env bash\nexit 127\n' >"$nogit/git"
chmod +x "$nogit/git"
got=$(lock_age "$nogit:$stub" "$repo")
[ "$got" = null ] || fail "no git" "age $got, want null"

printf 'ok mac status lock age\n'
