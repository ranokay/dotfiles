#!/usr/bin/env bash
# mac clean's file modes: --installers moves only .dmg and .pkg files in
# ~/Downloads older than the budget to the Trash; --mise hands tool versions
# to `mise prune` and removes only the shims dir; --backups finds Home
# Manager's backups in $HOME, ~/.config and ~/.ssh. A dry run changes nothing.
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
task="$here/../mise-tasks/mac/clean"
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT

: "${MAC_EXPECTED:?set MAC_EXPECTED to the generated expected.json}"

fail() {
  printf 'FAIL %s: %s\n' "$1" "$2" >&2
  exit 1
}

home=$scratch/home
mkdir -p "$home/Downloads" "$home/.ssh" "$home/.config/app" "$home/.local/share/mise/shims" \
  "$home/.local/share/mise/installs/node" "$scratch/bin"
age=$(jq -r '.budgets.installerAgeDays' "$MAC_EXPECTED")
old=$(date -v-"$((age + 5))"d +%Y%m%d0000 2>/dev/null || date -d "-$((age + 5)) days" +%Y%m%d0000)
touch -t "$old" "$home/Downloads/old.dmg" "$home/Downloads/old.pkg" "$home/Downloads/old.zip"
touch "$home/Downloads/new.dmg"
touch "$home/.ssh/config.before-nix-darwin" "$home/.config/app/x.before-nix-darwin" \
  "$home/.zshrc.before-nix-darwin"

cat >"$scratch/bin/trash" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$@" >>"$STUB_DIR/trash.log"
STUB
cat >"$scratch/bin/mise" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$*" >>"$STUB_DIR/mise.log"
STUB
chmod +x "$scratch/bin/trash" "$scratch/bin/mise"

run() { # name want-exit env...
  local name=$1 want=$2 status=0
  shift 2
  : >"$scratch/trash.log"
  : >"$scratch/mise.log"
  env HOME="$home" STUB_DIR="$scratch" MAC_EXPECTED="$MAC_EXPECTED" \
    MAC_TRASH="$scratch/bin/trash" MAC_MISE="$scratch/bin/mise" PATH="$PATH" "$@" \
    bash "$task" >"$scratch/out" 2>&1 || status=$?
  [ "$status" -eq "$want" ] || fail "$name" "exit $status, want $want: $(cat "$scratch/out")"
}

name="installers dry run"
run "$name" 0 usage_installers=true usage_dry_run=true
[ ! -s "$scratch/trash.log" ] || fail "$name" "trashed $(cat "$scratch/trash.log")"
grep -q "would move $home/Downloads/old.dmg" "$scratch/out" || fail "$name" "$(cat "$scratch/out")"
printf 'ok %s\n' "$name"

name="installers"
run "$name" 0 usage_installers=true
got=$(sort "$scratch/trash.log")
want=$(printf '%s\n' "$home/Downloads/old.dmg" "$home/Downloads/old.pkg")
[ "$got" = "$want" ] || fail "$name" "trashed:
$got
want:
$want"
printf 'ok %s\n' "$name"

name="installers without Downloads"
mv "$home/Downloads" "$home/Downloads.away"
run "$name" 0 usage_installers=true
grep -q "no installers older than" "$scratch/out" || fail "$name" "$(cat "$scratch/out")"
mv "$home/Downloads.away" "$home/Downloads"
printf 'ok %s\n' "$name"

name="mise dry run"
run "$name" 0 usage_mise=true usage_dry_run=true
[ "$(cat "$scratch/mise.log")" = "prune --dry-run" ] || fail "$name" "mise calls: $(cat "$scratch/mise.log")"
[ -d "$home/.local/share/mise/shims" ] || fail "$name" "removed the shims dir"
printf 'ok %s\n' "$name"

name="mise"
run "$name" 0 usage_mise=true
[ "$(cat "$scratch/mise.log")" = "prune" ] || fail "$name" "mise calls: $(cat "$scratch/mise.log")"
[ ! -e "$home/.local/share/mise/shims" ] || fail "$name" "kept the shims dir"
[ -d "$home/.local/share/mise/installs/node" ] || fail "$name" "removed installs; prune owns them"
printf 'ok %s\n' "$name"

name="backups"
run "$name" 0 usage_backups=true
for file in .ssh/config.before-nix-darwin .config/app/x.before-nix-darwin .zshrc.before-nix-darwin; do
  [ ! -e "$home/$file" ] || fail "$name" "kept $file"
done
printf 'ok %s\n' "$name"

printf 'ok mac-clean\n'
