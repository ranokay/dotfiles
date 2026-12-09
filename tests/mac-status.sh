#!/usr/bin/env bash
# mac status reads the lock age from the committer time of the last commit
# that touched flake.lock, not the file mtime: a checkout or `git restore`
# resets the mtime. A dirty lock is 0 days old; a missing lock, a repository
# with no commit touching the lock, a lock in a subdirectory of another
# repository, a git that cannot answer, and a directory that is not a
# repository are JSON null. Each direct input's age comes from its pinned
# revision's lastModified. The real task runs against fixtures through
# MAC_DOTFILES, so the machine's own checkout is never read. [#37]
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
task=$here/../mise-tasks/mac/status
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT

# status also sizes /nix and the free space. df and du are stubs: df reports
# 20 GiB used (or DF_USED) and 80 GiB free on whatever mount it is asked
# about (or on DF_MOUNT when set), and du reports 7.0G, or nothing with
# DU_EMPTY. The markers prove the task used them instead of a df or du
# earlier on its own PATH. [#57]
stub=$scratch/bin
mkdir -p "$stub"
cat >"$stub/df" <<EOF
#!/usr/bin/env bash
touch "$scratch/df-used"
printf 'Filesystem 1024-blocks Used Available Capacity Mounted on\n'
printf '/dev/fixture 104857600 %s 83886080 20%% %s\n' "\${DF_USED:-20971520}" "\${DF_MOUNT:-\${!#}}"
EOF
cat >"$stub/du" <<EOF
#!/usr/bin/env bash
touch "$scratch/du-used"
[ -n "\${DU_EMPTY:-}" ] || printf '7.0G\t%s\n' "\${!#}"
EOF
chmod +x "$stub/df" "$stub/du"

fail() {
  printf 'FAIL %s: %s\n' "$1" "$2" >&2
  exit 1
}

task_env() { # bin-prefix dotfiles
  # MAC_NO_PROFILE_PATH keeps _lib from prepending the real Nix profile ahead
  # of the stubs; the ceiling keeps git from seeing a repository above $scratch.
  MAC_NO_PROFILE_PATH=1 GIT_CEILING_DIRECTORIES="$scratch" \
    PATH="$1:$PATH" MAC_DOTFILES="$2" bash "$task"
}

lock_age() { # bin-prefix dotfiles
  local out status=0
  out=$(usage_json=true task_env "$1" "$2") || status=$?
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
[ -f "$scratch/df-used" ] || fail "stub" "the fixture's df was shadowed"

# /nix is a mount point: df gives its size, and du never walks the store.
# Each case clears the markers so it sees only its own run.
disk() { # env...
  rm -f "$scratch/df-used" "$scratch/du-used"
  env "$@" MAC_NO_PROFILE_PATH=1 GIT_CEILING_DIRECTORIES="$scratch" \
    PATH="$stub:$PATH" MAC_DOTFILES="$repo" bash "$task" | sed -n 's/^disk        //p'
}
line=$(disk)
[ "$line" = "80 GiB free, /nix 20.0G" ] || fail "df size" "[$line], want [80 GiB free, /nix 20.0G]"
[ ! -e "$scratch/du-used" ] || fail "df size" "du ran although /nix is a mount point"

# /nix is not a mount point: df would size its parent volume, so du does.
line=$(disk DF_MOUNT=/)
[ "$line" = "80 GiB free, /nix 7.0G" ] || fail "du fallback" "[$line], want [80 GiB free, /nix 7.0G]"
[ -f "$scratch/du-used" ] || fail "du fallback" "du did not run"

# A df row without a number is no answer either, so du sizes the store.
line=$(disk DF_USED=-)
[ "$line" = "80 GiB free, /nix 7.0G" ] || fail "df without a number" "[$line], want [80 GiB free, /nix 7.0G]"
[ -f "$scratch/du-used" ] || fail "df without a number" "du did not run"

# Neither answers: the row says unknown instead of ending blank.
line=$(disk DF_MOUNT=/ DU_EMPTY=1)
[ "$line" = "80 GiB free, /nix unknown" ] || fail "no size" "[$line], want [80 GiB free, /nix unknown]"
[ -f "$scratch/du-used" ] || fail "no size" "du did not run"

# The human row says the same age as the JSON field.
line=$(task_env "$stub" "$repo" | sed -n 's/^flake\.lock  //p')
[ "$line" = "3 day(s) old" ] || fail "human row" "[$line], want [3 day(s) old]"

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

# A lock in a subdirectory of another repository is not that repository's.
nested=$scratch/nested
mkdir -p "$nested/sub"
git -C "$nested" init -q
printf '{}\n' >"$nested/flake.lock"
git -C "$nested" add flake.lock
GIT_AUTHOR_DATE="@$stamp +0000" GIT_COMMITTER_DATE="@$stamp +0000" \
  git -C "$nested" -c user.name=test -c user.email=test@example.com \
  -c commit.gpgsign=false commit -q -m lock
printf '{}\n' >"$nested/sub/flake.lock"
expect "subdirectory of a repository" null "$stub" "$nested/sub"

# A committer date in the future clamps to 0, like the generation ages.
future=$scratch/future
mkdir -p "$future"
git -C "$future" init -q
printf '{}\n' >"$future/flake.lock"
git -C "$future" add flake.lock
ahead=$(($(date +%s) + 5 * 86400))
GIT_AUTHOR_DATE="@$ahead +0000" GIT_COMMITTER_DATE="@$ahead +0000" \
  git -C "$future" -c user.name=test -c user.email=test@example.com \
  -c commit.gpgsign=false commit -q -m future
expect "future commit clamps to zero" 0 "$stub" "$future"

# A git that cannot answer: a stub that exits 127, ahead of the real one.
nogit=$scratch/nogit
mkdir -p "$nogit"
printf '#!/usr/bin/env bash\nexit 127\n' >"$nogit/git"
chmod +x "$nogit/git"
expect "git unavailable (127)" null "$nogit:$stub" "$repo"

# A git that answers with junk must not crash the age arithmetic.
badgit=$scratch/badgit
mkdir -p "$badgit"
cat >"$badgit/git" <<EOF
#!/usr/bin/env bash
case "\$*" in
  *rev-parse*) printf '%s\n' "$(cd "$repo" && pwd -P)" ;;
  *status*) ;;
  *log*) printf 'not-a-timestamp\n' ;;
esac
EOF
chmod +x "$badgit/git"
expect "non-numeric git output" null "$badgit:$stub" "$repo"

# The running system's revision comes from its darwin-version.json, and the
# commits behind count the checkout's HEAD commits it lacks. A dirty build's
# "-dirty" suffix becomes revision_dirty; a system that predates the record,
# or a revision outside the checkout's history, counts nothing (null). [#81]
revrepo=$scratch/revrepo
mkdir -p "$revrepo"
git -C "$revrepo" init -q
commit() { # message
  git -C "$revrepo" -c user.name=test -c user.email=test@example.com \
    -c commit.gpgsign=false commit -q --allow-empty -m "$1"
}
commit applied
applied=$(git -C "$revrepo" rev-parse HEAD)
commit second
commit third

running=$scratch/running
mkdir -p "$running"
revision() { # darwin-version.json-content → the three JSON fields
  printf '%s\n' "$1" >"$running/darwin-version.json"
  local out status=0
  out=$(usage_json=true MAC_RUNNING_SYSTEM="$running" task_env "$stub" "$revrepo") || status=$?
  [ "$status" -eq 0 ] || fail "revision task" "exit $status, want 0"
  printf '%s\n' "$out" | jq -c '[.revision, .revision_dirty, .commits_behind_head]'
}
expect_revision() { # name content want
  local got
  got=$(revision "$2")
  [ "$got" = "$3" ] || fail "$1" "$got, want $3"
}

expect_revision "clean revision" "{\"configurationRevision\":\"$applied\"}" "[\"$applied\",false,2]"
expect_revision "dirty revision" "{\"configurationRevision\":\"$applied-dirty\"}" "[\"$applied\",true,2]"
expect_revision "no revision recorded" '{"darwinLabel":"27.05.0"}' '[null,false,null]'
expect_revision "unreadable file" 'not json' '[null,false,null]'
foreign=0123456789abcdef0123456789abcdef01234567
expect_revision "revision outside the history" "{\"configurationRevision\":\"$foreign\"}" "[\"$foreign\",false,null]"
head=$(git -C "$revrepo" rev-parse HEAD)
expect_revision "revision at HEAD" "{\"configurationRevision\":\"$head\"}" "[\"$head\",false,0]"
# A record with no commit part is no revision, and so not a dirty one.
expect_revision "dirty without a commit" '{"configurationRevision":"-dirty"}' '[null,false,null]'
# A value that is not a commit id, even one shaped like an option, counts
# nothing.
expect_revision "not a commit id" '{"configurationRevision":"--output=x"}' '["--output=x",false,null]'

# The human row says the same as the JSON fields.
row() { # content
  printf '%s\n' "$1" >"$running/darwin-version.json"
  MAC_RUNNING_SYSTEM="$running" task_env "$stub" "$revrepo" | sed -n 's/^revision    //p'
}
line=$(row "{\"configurationRevision\":\"$applied-dirty\"}")
want="${applied:0:7} with uncommitted changes, 2 commit(s) behind HEAD"
[ "$line" = "$want" ] || fail "revision row" "[$line], want [$want]"
want="unknown (applied before revisions were recorded)"
for record in '{}' 'not json' '{"configurationRevision":"-dirty"}'; do
  line=$(row "$record")
  [ "$line" = "$want" ] || fail "unknown revision row for $record" "[$line], want [$want]"
done

# Input ages: each root input's pinned revision, in days since upstream
# committed it, clamped at 0; an input that follows another, or whose node
# has no lastModified, is left out. The text row lists them oldest first.
ages() { # lock-content
  printf '%s\n' "$1" >"$repo/flake.lock"
  usage_json=true task_env "$stub" "$repo" | jq -cS '.input_age_days'
}
now=$(date +%s)
lock=$(jq -n --argjson now "$now" '{
  root: "root",
  nodes: {
    root: { inputs: { nixpkgs: "nixpkgs_2", "home-manager": "home-manager", follows: ["home-manager", "nixpkgs"], bare: "bare", future: "future" } },
    nixpkgs_2: { locked: { lastModified: ($now - 5 * 86400 - 60) } },
    "home-manager": { locked: { lastModified: ($now - 40 * 86400) } },
    bare: { locked: {} },
    future: { locked: { lastModified: ($now + 86400) } }
  },
  version: 7
}')
got=$(ages "$lock")
want='{"future":0,"home-manager":40,"nixpkgs":5}'
[ "$got" = "$want" ] || fail "input ages" "$got, want $want"
line=$(task_env "$stub" "$repo" | sed -n 's/^inputs      //p')
[ "$line" = "home-manager 40d, nixpkgs 5d, future 0d" ] || fail "inputs row" "[$line]"
empty='{"root":"root","nodes":{"root":{}},"version":7}'
[ "$(ages "$empty")" = '{}' ] || fail "lock without inputs" "$(ages "$empty")"
[ -z "$(task_env "$stub" "$repo" | sed -n 's/^inputs      //p')" ] || fail "inputs row without inputs" "printed one"
for unreadable in 'not json' '{}'; do
  [ "$(ages "$unreadable")" = null ] || fail "unreadable lock $unreadable" "$(ages "$unreadable")"
done
rm "$repo/flake.lock"
[ "$(usage_json=true task_env "$stub" "$repo" | jq -c '.input_age_days')" = null ] || fail "no lock" "not null"
git -C "$repo" checkout -q -- flake.lock

printf 'ok mac status lock age, revision and input ages\n'
