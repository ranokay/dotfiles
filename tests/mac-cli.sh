#!/usr/bin/env bash
# The `mac` program (ADR 0010) against fixture tasks and a stub mise: help is
# generated from every visible task's #MISE description and #USAGE flags, a
# command forwards to `mise run mac:<command> -- …`, an unknown or hidden one
# exits 2, and the repo copy wins inside the repository. The real task
# headers must produce a line per task. Color follows _lib's rule: never with
# NO_COLOR or a pipe, always with CLICOLOR_FORCE unless NO_COLOR is set.
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
mac=$here/../modules/home/mac-cli.sh
lib=$here/../mise-tasks/mac/_lib
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT

fail() {
  printf 'FAIL %s: %s\n' "$1" "$2" >&2
  exit 1
}

esc=$'\033'

mkdir -p "$scratch/tasks" "$scratch/bin" "$scratch/dotfiles/mise-tasks/mac" "$scratch/elsewhere"
cat >"$scratch/tasks/doctor" <<'EOF'
#!/usr/bin/env bash
#MISE description="Audit the machine"
#USAGE flag "--json" help="Machine-readable output"
EOF
cat >"$scratch/tasks/status" <<'EOF'
#!/usr/bin/env bash
#MISE description="Show the generation"
EOF
cat >"$scratch/tasks/_lib" <<'EOF'
#MISE description="Shared helpers"
#MISE hide=true
EOF
cp "$scratch/tasks/status" "$scratch/dotfiles/mise-tasks/mac/repo-only"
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
[[ $out != *repo-only* ]] || fail "$name" "listed the repo copy outside the repository"
[[ $out != *"$esc"* ]] || fail "$name" "escape codes in piped output"
printf 'ok %s\n' "$name"

name="help, -h and --help print the same help"
for arg in help -h --help; do
  [ "$(run "$arg")" = "$out" ] || fail "$name" "mac $arg differs"
done
printf 'ok %s\n' "$name"

name="a command forwards to mise with its arguments"
run doctor --json || fail "$name" "exited $?"
[ "$(cat "$scratch/mise-args")" = "run mac:doctor -- --json" ] ||
  fail "$name" "mise got '$(cat "$scratch/mise-args")'"
printf 'ok %s\n' "$name"

name="unknown, hidden and malformed commands exit 2"
rm -f "$scratch/mise-args"
for arg in nope _lib ../tasks/doctor DOCTOR; do
  status=0
  err=$(run "$arg" 2>&1 >/dev/null) || status=$?
  [ "$status" -eq 2 ] || fail "$name" "mac $arg exited $status"
  [[ $err == "mac: unknown command: $arg"*"usage: mac"* ]] || fail "$name" "mac $arg printed: $err"
done
[ ! -e "$scratch/mise-args" ] || fail "$name" "mise ran for an unknown command"
printf 'ok %s\n' "$name"

name="inside the repository the repo copy wins"
out=$(cd "$scratch/dotfiles" && run) || fail "$name" "exited $?"
[[ $out == *"repo-only"* ]] || fail "$name" "missing the repo task: $out"
[[ $out != *"doctor"* ]] || fail "$name" "listed the global tasks inside the repository"
(cd "$scratch/dotfiles" && run repo-only) || fail "$name" "repo-only exited $?"
[ "$(cat "$scratch/mise-args")" = "run mac:repo-only --" ] || fail "$name" "mise got '$(cat "$scratch/mise-args")'"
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
paint() { bash -c '. "$1"; paint 1 "$2" text; warning text 2>&1' _ "$lib" "$1"; }
[ "$(CLICOLOR_FORCE=1 paint ok)" = "${esc}[32mtext${esc}[0m${esc}[33mwarning:${esc}[0m text" ] ||
  fail "$name" "_lib painted '$(CLICOLOR_FORCE=1 paint ok)'"
[ "$(paint ok)" = "textwarning: text" ] || fail "$name" "_lib painted a pipe: '$(paint ok)'"
[ "$(NO_COLOR=1 CLICOLOR_FORCE=1 paint fail)" = "textwarning: text" ] ||
  fail "$name" "_lib painted with NO_COLOR"
printf 'ok %s\n' "$name"

name="zsh completion parses"
zsh -n "$here/../modules/home/mac-completion.zsh" || fail "$name" "zsh -n failed"
printf 'ok %s\n' "$name"

printf 'ok mac-cli\n'
