#!/usr/bin/env bash
# The `mac` program (ADR 0010) against fixture tasks: help is generated from
# every visible task's #MISE description and #USAGE flags, a command runs its
# task file with usage_* set as mise would and keeps its exit code, a flag the
# task does not declare and an unknown or hidden command exit 2, and the repo
# copy wins inside the repository unless MAC_TASKS names another. The real task headers must produce a line per task. Color follows
# _lib's rule: never with NO_COLOR or a pipe, always with CLICOLOR_FORCE
# unless NO_COLOR is set.
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
mac=$here/../modules/home/mac/mac-cli.sh
lib=$here/../mise-tasks/mac/_lib
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT

fail() {
  printf 'FAIL %s: %s\n' "$1" "$2" >&2
  exit 1
}

esc=$'\033'

mkdir -p "$scratch/tasks" "$scratch/bin" "$scratch/dotfiles/mise-tasks/mac" "$scratch/elsewhere"
# Each fixture task prints what it was given and exits with $TASK_EXIT.
cat >"$scratch/tasks/doctor" <<'EOF'
#!/usr/bin/env bash
#MISE description="Audit the machine"
#USAGE flag "--json" help="Machine-readable output"
printf 'doctor json=%s args=%s\n' "${usage_json:-}" "$#"
exit "${TASK_EXIT:-0}"
EOF
cat >"$scratch/tasks/status" <<'EOF'
#!/usr/bin/env bash
#MISE description="Show the generation"
#USAGE flag "--at:time" help="Colon in the flag"
#USAGE flag "--dry-run" help="Second flag"
printf 'status at=%s dry=%s\n' "${usage_at_time:-}" "${usage_dry_run:-}"
EOF
chmod +x "$scratch/tasks/doctor" "$scratch/tasks/status"
cat >"$scratch/tasks/_lib" <<'EOF'
#MISE description="Shared helpers"
#MISE hide=true
EOF
# A hidden task with a name mac would accept: only the header hides it.
cat >"$scratch/tasks/hidden-task" <<'EOF'
#MISE description="Not for people"
#MISE hide=true
EOF
# A visible task whose name mac rejects: help must not offer it.
cat >"$scratch/tasks/Bad_Name" <<'EOF'
#MISE description="Not a command"
EOF
cp "$scratch/tasks/status" "$scratch/dotfiles/mise-tasks/mac/repo-only"
# mac no longer goes through mise; a stub that records any call proves it.
cat >"$scratch/bin/mise" <<EOF
#!/usr/bin/env bash
printf '%s\n' "\$*" >"$scratch/mise-args"
EOF
chmod +x "$scratch/bin/mise"

export PATH="$scratch/bin:$PATH" MAC_TASKS="$scratch/tasks" MAC_DOTFILES="$scratch/dotfiles"
unset NO_COLOR CLICOLOR_FORCE
cd "$scratch/elsewhere"

run() { bash "$mac" "$@"; }

name="no arguments lists every visible task"
out=$(run) || fail "$name" "exited $?"
for want in "doctor    Audit the machine" "--json           Machine-readable output" "status    Show the generation"; do
  [[ $out == *"$want"* ]] || fail "$name" "missing '$want' in: $out"
done
[[ $out != *"Shared helpers"* ]] || fail "$name" "listed the hidden _lib"
[[ $out != *"Not for people"* ]] || fail "$name" "listed hidden-task"
[[ $out != *"Not a command"* ]] || fail "$name" "listed Bad_Name, which mac rejects"
[[ $out != *repo-only* ]] || fail "$name" "listed the repo copy outside the repository"
[[ $out != *"$esc"* ]] || fail "$name" "escape codes in piped output"
printf 'ok %s\n' "$name"

name="help, -h and --help print the same help"
for arg in help -h --help; do
  [ "$(run "$arg")" = "$out" ] || fail "$name" "mac $arg differs"
done
printf 'ok %s\n' "$name"

name="a command runs its task with usage_* set, not through mise"
out=$(run doctor --json) || fail "$name" "exited $?"
[ "$out" = "doctor json=true args=0" ] || fail "$name" "the task printed '$out'"
out=$(run doctor) || fail "$name" "exited $?"
[ "$out" = "doctor json= args=0" ] || fail "$name" "without the flag: '$out'"
out=$(run status --dry-run --at:time) || fail "$name" "exited $?"
[ "$out" = "status at=true dry=true" ] || fail "$name" "two flags: '$out'"
out=$(run doctor -- --json) || fail "$name" "exited $?"
[ "$out" = "doctor json=true args=0" ] || fail "$name" "mise's -- separator: '$out'"
[ ! -e "$scratch/mise-args" ] || fail "$name" "mise ran: $(cat "$scratch/mise-args")"
printf 'ok %s\n' "$name"

name="the task's exit code is mac's, with nothing added"
status=0
err=$(TASK_EXIT=1 run doctor 2>&1 >/dev/null) || status=$?
[ "$status" -eq 1 ] || fail "$name" "exited $status, want 1"
[ -z "$err" ] || fail "$name" "printed on stderr: $err"
printf 'ok %s\n' "$name"

name="a flag the task does not declare exits 2 before the task runs"
for args in "doctor --nope" "doctor json" "status --json" "doctor -q" "doctor -e" "doctor --json=true"; do
  status=0
  # shellcheck disable=SC2086 # each row is several arguments
  err=$(run $args 2>&1) || status=$?
  [ "$status" -eq 2 ] || fail "$name" "mac $args exited $status, want 2"
  [[ $err == "mac ${args%% *}: unknown argument: ${args#* }"*"usage: mac ${args%% *}"* ]] ||
    fail "$name" "mac $args printed: $err"
  [[ $err != *"doctor json="* && $err != *"status at="* ]] || fail "$name" "mac $args ran the task"
done
printf 'ok %s\n' "$name"

# A task may declare -h, --help or a one-dash flag; the task gets them, and
# a task file without its execute bit is an error naming it.
mkdir -p "$scratch/own-tasks"
cat >"$scratch/own-tasks/own" <<'EOF'
#!/usr/bin/env bash
#MISE description="Declares its own help"
#USAGE flag "--help" help="The task's own help"
#USAGE flag "-v" help="One dash"
printf 'own help=%s v=%s\n' "${usage_help:-}" "${usage_v:-}"
EOF
chmod +x "$scratch/own-tasks/own"
cp "$scratch/own-tasks/own" "$scratch/own-tasks/stale"
chmod -x "$scratch/own-tasks/stale"

name="a declared --help or one-dash flag reaches the task"
out=$(MAC_TASKS=$scratch/own-tasks run own --help -v) || fail "$name" "exited $?"
[ "$out" = "own help=true v=true" ] || fail "$name" "the task printed '$out'"
out=$(MAC_TASKS=$scratch/own-tasks run own -h) || fail "$name" "-h exited $?"
[[ $out == "usage: mac own [--help] [-v]"* ]] || fail "$name" "an undeclared -h printed '$out'"
printf 'ok %s\n' "$name"

name="a task file without its execute bit exits 2 naming it"
status=0
err=$(MAC_TASKS=$scratch/own-tasks run stale 2>&1) || status=$?
[ "$status" -eq 2 ] || fail "$name" "exited $status, want 2"
[[ $err == "mac stale: $scratch/own-tasks/stale is not executable" ]] || fail "$name" "printed: $err"
printf 'ok %s\n' "$name"

name="mac runs a task with no mise on PATH"
mkdir -p "$scratch/no-mise"
for tool in bash sed grep; do ln -s "$(command -v "$tool")" "$scratch/no-mise/$tool"; done
out=$(PATH=$scratch/no-mise bash "$mac" doctor --json) || fail "$name" "exited $?"
[ "$out" = "doctor json=true args=0" ] || fail "$name" "the task printed '$out'"
printf 'ok %s\n' "$name"

name="a command's --help lists its flags"
out=$(run status --help) || fail "$name" "exited $?"
[[ $out == "usage: mac status [--at:time] [--dry-run]"*"--dry-run"*"Second flag"* ]] ||
  fail "$name" "printed: $out"
[ "$(run status -h)" = "$out" ] || fail "$name" "-h differs from --help"
printf 'ok %s\n' "$name"

name="unknown, hidden and malformed commands exit 2"
rm -f "$scratch/mise-args"
for arg in nope _lib hidden-task Bad_Name ../tasks/doctor DOCTOR; do
  status=0
  err=$(run "$arg" 2>&1 >/dev/null) || status=$?
  [ "$status" -eq 2 ] || fail "$name" "mac $arg exited $status"
  [[ $err == "mac: unknown command: $arg"*"usage: mac"* ]] || fail "$name" "mac $arg printed: $err"
done
[ ! -e "$scratch/mise-args" ] || fail "$name" "mise ran for an unknown command"
printf 'ok %s\n' "$name"

# The installed program has no MAC_TASKS; inside the repository it reads the
# repo copy, with or without a trailing slash on the checkout's path.
in_repo() { (cd "$scratch/dotfiles" && env -u MAC_TASKS "$@"); } # [VAR=value...] command...

name="inside the repository the repo copy wins"
out=$(in_repo bash "$mac") || fail "$name" "exited $?"
[[ $out == *"repo-only"* ]] || fail "$name" "missing the repo task: $out"
[[ $out != *"doctor"* ]] || fail "$name" "listed the global tasks inside the repository"
out=$(in_repo bash "$mac" repo-only --dry-run) || fail "$name" "repo-only exited $?"
[ "$out" = "status at= dry=true" ] || fail "$name" "repo-only printed '$out'"
out=$(in_repo MAC_DOTFILES="$scratch/dotfiles/" bash "$mac") || fail "$name" "exited $? with a trailing slash"
[[ $out == *"repo-only"* ]] || fail "$name" "a trailing slash on MAC_DOTFILES hid the repo copy: $out"
printf 'ok %s\n' "$name"

# mac picks the task directory before any _lib exists to source, so it keeps
# its own copy of the worktree rule; the two must not drift apart.
name="mac and _lib resolve a worktree with the same function"
function_body() { awk '/^linked_worktree\(\) \{/ { on = 1 } on { print } on && /^}$/ { exit }' "$1"; }
[ -n "$(function_body "$lib")" ] && [ "$(function_body "$lib")" = "$(function_body "$mac")" ] ||
  fail "$name" "the linked_worktree functions in _lib and mac-cli.sh differ"
printf 'ok %s\n' "$name"

# A linked worktree of the checkout runs its own tasks, and _lib reads and
# builds that worktree, saying so; the checkout itself and an unrelated
# repository keep the checkout's tasks. Paths are compared as git prints them,
# with symlinks resolved. The fixture's git reads no machine configuration.
name="a linked worktree runs its own tasks on its own checkout"
export GIT_CONFIG_GLOBAL=$scratch/gitconfig GIT_CONFIG_NOSYSTEM=1
printf '[init]\n\tdefaultBranch = main\n' >"$GIT_CONFIG_GLOBAL"
home=$scratch/home
mkdir -p "$home/dotfiles/mise-tasks/mac"
cp "$lib" "$home/dotfiles/mise-tasks/mac/_lib"
cat >"$home/dotfiles/mise-tasks/mac/where" <<'EOF'
#!/usr/bin/env bash
#MISE description="Print the checkout"
TASK_DIR=$(cd "$(dirname "$0")" && pwd)
. "$TASK_DIR/_lib"
need_repo
printf 'tasks=%s dotfiles=%s\n' "$TASK_DIR" "$DOTFILES"
EOF
chmod +x "$home/dotfiles/mise-tasks/mac/where"
: >"$home/dotfiles/flake.nix"
git -C "$home/dotfiles" init -q
git -C "$home/dotfiles" add -A
git -C "$home/dotfiles" -c user.name=test -c user.email=test@example.com -c commit.gpgsign=false \
  commit -q -m fixture
git -C "$home/dotfiles" worktree add -q "$scratch/linked" 2>/dev/null
mkdir -p "$scratch/linked/sub" "$scratch/other"
git -C "$scratch/other" init -q
linked=$(cd "$scratch/linked" && pwd -P)
in_dir() { # dir command...
  local dir=$1
  shift
  (cd "$dir" && env -u MAC_TASKS -u MAC_DOTFILES HOME="$home" MAC_NO_PROFILE_PATH=1 \
    GIT_CEILING_DIRECTORIES="$scratch" "$@")
}
err=$(in_dir "$scratch/linked/sub" bash "$mac" where 2>&1 >"$scratch/out") || fail "$name" "exited $?: $err"
[ "$(cat "$scratch/out")" = "tasks=$linked/mise-tasks/mac dotfiles=$linked" ] ||
  fail "$name" "printed '$(cat "$scratch/out")'"
[ "$err" = "checkout: $linked (a linked worktree of ~/dotfiles)" ] || fail "$name" "said '$err'"
# The checkout, and any directory in it, is no linked worktree: its own
# tasks run on it, without the notice.
for dir in "$home/dotfiles" "$home/dotfiles/mise-tasks"; do
  out=$(in_dir "$dir" bash "$mac" where 2>&1) || fail "$name" "$dir exited $?"
  [ "$out" = "tasks=$home/dotfiles/mise-tasks/mac dotfiles=$home/dotfiles" ] ||
    fail "$name" "$dir printed '$out'"
done
status=0
out=$(in_dir "$scratch/other" bash "$mac" where 2>&1) || status=$?
# Outside both, mac looks for Home Manager's links, which the fixture lacks.
[ "$status" -eq 2 ] && [[ $out == "mac: no tasks at $home/.config/mise/tasks/mac;"* ]] ||
  fail "$name" "an unrelated repository used the checkout's repo copy or the worktree: $out"
printf 'ok %s\n' "$name"

# A worktree without its own tasks runs Home Manager's, on the worktree's
# flake; one without a flake is no checkout to either side, so Home
# Manager's tasks run on ~/dotfiles.
name="a worktree missing its tasks or its flake falls back the same way on both sides"
links=$home/.config/mise/tasks/mac
mkdir -p "$links"
cp "$home/dotfiles/mise-tasks/mac/_lib" "$home/dotfiles/mise-tasks/mac/where" "$links/"
git -C "$home/dotfiles" worktree add -q --detach "$scratch/no-tasks" 2>/dev/null
rm -r "$scratch/no-tasks/mise-tasks"
no_tasks=$(cd "$scratch/no-tasks" && pwd -P)
err=$(in_dir "$scratch/no-tasks" bash "$mac" where 2>&1 >"$scratch/out") || fail "$name" "no tasks exited $?: $err"
[ "$(cat "$scratch/out")" = "tasks=$links dotfiles=$no_tasks" ] ||
  fail "$name" "without tasks printed '$(cat "$scratch/out")'"
[ "$err" = "checkout: $no_tasks (a linked worktree of ~/dotfiles)" ] || fail "$name" "without tasks said '$err'"
git -C "$home/dotfiles" worktree add -q --detach "$scratch/no-flake" 2>/dev/null
rm "$scratch/no-flake/flake.nix"
out=$(in_dir "$scratch/no-flake" bash "$mac" where 2>&1) || fail "$name" "no flake exited $?"
[ "$out" = "tasks=$links dotfiles=$home/dotfiles" ] || fail "$name" "without a flake printed '$out'"
printf 'ok %s\n' "$name"

name="an explicit MAC_TASKS wins inside the repository"
out=$(cd "$scratch/dotfiles" && run) || fail "$name" "exited $?"
[[ $out == *"doctor"* && $out != *"repo-only"* ]] || fail "$name" "did not read MAC_TASKS: $out"
printf 'ok %s\n' "$name"

name="a missing task directory is an error naming it"
status=0
err=$(MAC_TASKS=$scratch/none run doctor 2>&1 >/dev/null) || status=$?
[ "$status" -eq 2 ] || fail "$name" "exited $status, want 2"
[[ $err == "mac: no tasks at $scratch/none;"* ]] || fail "$name" "printed: $err"
printf 'ok %s\n' "$name"

name="the real task headers"
out=$(MAC_TASKS=$here/../mise-tasks/mac run) || fail "$name" "exited $?"
for file in "$here"/../mise-tasks/mac/*; do
  task=${file##*/}
  if grep -q '^#MISE hide=true' "$file"; then
    [[ $out != *"$(printf '%-9s' "$task") "* ]] || fail "$name" "listed hidden $task"
    continue
  fi
  description=$(sed -n 's/^#MISE description="\(.*\)"$/\1/p' "$file")
  [ -n "$description" ] || fail "$name" "$task has no #MISE description"
  [[ $out == *"$(printf '%-9s' "$task") $description"* ]] || fail "$name" "no line for $task"
done
printf 'ok %s\n' "$name"

name="color follows NO_COLOR and CLICOLOR_FORCE"
[[ $(CLICOLOR_FORCE=1 run) == *"${esc}[1mdoctor"* ]] || fail "$name" "no bold with CLICOLOR_FORCE"
[[ $(NO_COLOR=1 CLICOLOR_FORCE=1 run) != *"$esc"* ]] || fail "$name" "escape codes with NO_COLOR"
lib_paint() { bash -c '. "$1"; paint 1 "$2" text; warning text 2>&1' _ "$lib" "$1"; }
got=$(CLICOLOR_FORCE=1 lib_paint ok)
[ "$got" = "${esc}[32mtext${esc}[0m${esc}[33mwarning:${esc}[0m text" ] || fail "$name" "_lib painted '$got'"
got=$(lib_paint ok)
[ "$got" = "textwarning: text" ] || fail "$name" "_lib painted a pipe: '$got'"
[ "$(NO_COLOR=1 CLICOLOR_FORCE=1 lib_paint fail)" = "textwarning: text" ] ||
  fail "$name" "_lib painted with NO_COLOR"
lib_call() { bash -c '. "$1"; shift; "$@"' _ "$lib" "$@"; }
got=$(CLICOLOR_FORCE=1 lib_call section head)
[ "$got" = "${esc}[1mhead${esc}[0m" ] || fail "$name" "section printed '$got'"
# A style paint does not know prints plain, never as a bold header.
got=$(CLICOLOR_FORCE=1 lib_call paint 1 skip text)
[ "$got" = text ] || fail "$name" "an unknown style painted '$got'"
printf 'ok %s\n' "$name"

name="--commands and --flags list what help shows"
got=$(run --commands)
[ "$got" = "$(printf 'doctor\tAudit the machine\nstatus\tShow the generation')" ] ||
  fail "$name" "--commands printed '$got'"
got=$(run --flags status)
[ "$got" = "$(printf -- '--at:time\tColon in the flag\n--dry-run\tSecond flag')" ] ||
  fail "$name" "--flags status printed '$got'"
got=$(run --flags repo-only 2>/dev/null) && fail "$name" "--flags accepted a task outside MAC_TASKS: '$got'"
for args in "--flags" "--flags nope" "--flags _lib" "--flags hidden-task" "--flags doctor status"; do
  status=0
  # shellcheck disable=SC2086 # each row is several arguments
  run $args >/dev/null 2>&1 || status=$?
  [ "$status" -eq 2 ] || fail "$name" "mac $args exited $status, want 2"
done
printf 'ok %s\n' "$name"

# The completion asks the program, so a stub _describe sees exactly what
# --commands and --flags print.
name="zsh completion offers commands, then a command's flags"
zsh -n "$here/../modules/home/mac/mac-completion.zsh" || fail "$name" "zsh -n failed"
mkdir -p "$scratch/fpath"
cp "$here/../modules/home/mac/mac-completion.zsh" "$scratch/fpath/_mac"
cat >"$scratch/bin/mac" <<EOF
#!/usr/bin/env bash
exec bash "$mac" "\$@"
EOF
chmod +x "$scratch/bin/mac"
complete() { # words...
  # shellcheck disable=SC2016 # zsh expands these, not bash
  zsh -fc 'fpath=("$1" $fpath); autoload -Uz _mac
    _describe() { print -rl -- "${(@P)4}"; }
    shift; words=("$@"); CURRENT=$#; _mac' _ "$scratch/fpath" "$@"
}
got=$(complete mac "")
[ "$got" = "$(printf 'doctor:Audit the machine\nstatus:Show the generation')" ] || fail "$name" "commands: '$got'"
# A colon in a flag is escaped, since _describe splits at the first one.
got=$(complete mac status "")
[ "$got" = "$(printf '%s\n' '--at\:time:Colon in the flag' '--dry-run:Second flag')" ] || fail "$name" "flags: '$got'"
printf 'ok %s\n' "$name"

name="zsh completion offers nothing when mac fails"
mkdir -p "$scratch/failbin"
printf '#!/usr/bin/env bash\nprintf "mac: broken\\n" >&2\nexit 2\n' >"$scratch/failbin/mac"
chmod +x "$scratch/failbin/mac"
got=$(PATH="$scratch/failbin:$PATH" complete mac "" 2>&1) || fail "$name" "the completion failed: $got"
[ -z "$got" ] || fail "$name" "offered '$got'"
printf 'ok %s\n' "$name"

printf 'ok mac-cli\n'
