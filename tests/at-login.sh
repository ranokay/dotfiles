#!/usr/bin/env bash
# Settings macOS reads only at login. The generated expectations mark them
# (`atLogin`); mac apply snapshots every declared value before activation and
# records the at-login ones that changed, and doctor's session row reports
# them until a login after that apply. A stub `defaults` answers from a
# table, and from a second one for -currentHost reads; MAC_SESSION_START
# stands in for loginwindow's start time.
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
lib=$here/../mise-tasks/mac/_lib
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

fail() {
  printf 'FAIL %s: %s\n' "$1" "$2" >&2
  exit 1
}

: "${MAC_GENERATED_EXPECTED:?set MAC_GENERATED_EXPECTED to the generated expected.json}"

name="the generated expectations mark the at-login defaults"
jq -e 'all(.defaults[]; .atLogin | type == "boolean")' "$MAC_GENERATED_EXPECTED" >/dev/null ||
  fail "$name" "a declared default has no boolean atLogin"
marked=$(jq -r '[.defaults[] | select(.atLogin) | "\(.domain) \(.key)"] | sort | join(", ")' "$MAC_GENERATED_EXPECTED")
case $marked in
  *"NSGlobalDomain KeyRepeat"*"com.apple.AppleMultitouchTrackpad Clicking"* | \
    *"com.apple.AppleMultitouchTrackpad Clicking"*"NSGlobalDomain KeyRepeat"*) ;;
  *) fail "$name" "marked [$marked]" ;;
esac
jq -e '.defaults[] | select(.domain == "com.apple.dock" and .key == "autohide") | .atLogin == false' \
  "$MAC_GENERATED_EXPECTED" >/dev/null || fail "$name" "the Dock's autohide is marked at-login"
printf 'ok %s\n' "$name"

mkdir -p "$work/bin"
cat >"$work/bin/defaults" <<'EOF'
#!/usr/bin/env bash
# defaults [-currentHost] read <domain> <key>: answer from DEFAULTS_TABLE,
# or from DEFAULTS_HOST_TABLE for -currentHost. A value may hold "\n".
table=${DEFAULTS_TABLE:?}
if [ "$1" = -currentHost ]; then
  table=${DEFAULTS_HOST_TABLE:?}
  shift
fi
awk -F '\t' -v d="$2" -v k="$3" '$1 == d && $2 == k { gsub(/\\n/, "\n", $3); print $3; found = 1 } END { exit !found }' "$table"
EOF
chmod +x "$work/bin/defaults"

jq '.defaults = [
  { domain: "NSGlobalDomain", key: "KeyRepeat", value: "2", byHost: false, atLogin: true },
  { domain: "com.example.host", key: "Mode", value: "1", byHost: true, atLogin: true },
  { domain: "com.apple.dock", key: "autohide", value: "1", byHost: false, atLogin: false },
  { domain: "com.example.list", key: "Items", value: "(a)", byHost: false, atLogin: false }
]' "$MAC_GENERATED_EXPECTED" >"$work/expected.json"

state=$work/state
pending_file=$state/mac/logout-pending
# Runs a _lib function in a fresh shell, which expands its own arguments.
# shellcheck disable=SC2016
in_lib() { # table host-table session-start command...
  local table=$1 host=$2 start=$3
  shift 3
  env MAC_NO_PROFILE_PATH=1 PATH="$work/bin:$PATH" DEFAULTS_TABLE="$table" DEFAULTS_HOST_TABLE="$host" \
    XDG_STATE_HOME="$state" MAC_FIXTURE=1 MAC_SESSION_START="$start" MAC_EXPECTED="$work/expected.json" \
    bash -c '. "$1"; shift; "$@"' _ "$lib" "$@"
}

printf 'NSGlobalDomain\tKeyRepeat\t6\ncom.apple.dock\tautohide\t0\ncom.example.list\tItems\t(\\n    a\\n)\n' >"$work/before"
printf 'NSGlobalDomain\tKeyRepeat\t2\ncom.apple.dock\tautohide\t1\ncom.example.list\tItems\t(\\n    a\\n)\n' >"$work/after"
printf 'com.example.host\tMode\t1\n' >"$work/host"
# The plain domain disagrees with the by-host answer, so a by-host key read
# without -currentHost shows as a change.
printf 'com.example.host\tMode\t9\n' >>"$work/before"
printf 'com.example.host\tMode\t8\n' >>"$work/after"

name="the snapshot keeps one line per declared default"
in_lib "$work/before" "$work/host" 0 snapshot_defaults "$work/expected.json" "$work/snapshot"
[ "$(wc -l <"$work/snapshot" | tr -d ' ')" = 4 ] || fail "$name" "$(cat "$work/snapshot")"
grep -qxF "$(printf 'com.example.list\tItems\tfalse\t(     a )')" "$work/snapshot" ||
  fail "$name" "a multi-line value was not flattened: $(cat "$work/snapshot")"
grep -qxF "$(printf 'com.example.host\tMode\ttrue\t1')" "$work/snapshot" ||
  fail "$name" "the by-host key was not read with -currentHost: $(cat "$work/snapshot")"
status=0
in_lib "$work/before" "$work/host" 0 snapshot_defaults "$work/expected.json" "$work/no-dir/snapshot" 2>/dev/null ||
  status=$?
[ "$status" -ne 0 ] || fail "$name" "a snapshot it could not write succeeded"
printf 'ok %s\n' "$name"

name="an apply records only the at-login values it changed"
now=$(date +%s)
out=$(in_lib "$work/after" "$work/host" $((now - 100)) record_at_login "$work/snapshot")
[ "$out" = "NSGlobalDomain KeyRepeat" ] || fail "$name" "printed [$out]"
[ "$(tail -n +2 "$pending_file")" = "NSGlobalDomain KeyRepeat" ] || fail "$name" "recorded [$(cat "$pending_file")]"
applied=$(awk -F '\t' 'NR == 1 && $1 == "applied" { print $2 }' "$pending_file")
[ "$applied" -ge "$now" ] || fail "$name" "stamped [$applied], want at least $now"
printf 'ok %s\n' "$name"

# The snapshot is now taken after the change, so this apply changes nothing:
# KeyRepeat is still printed only because the record carries it.
name="a later apply in the same session carries the pending ones"
in_lib "$work/after" "$work/host" 0 snapshot_defaults "$work/expected.json" "$work/snapshot"
out=$(in_lib "$work/after" "$work/host" $((now - 100)) record_at_login "$work/snapshot")
[ "$out" = "NSGlobalDomain KeyRepeat" ] || fail "$name" "printed [$out]"
[ "$(tail -n +2 "$pending_file")" = "NSGlobalDomain KeyRepeat" ] || fail "$name" "recorded [$(cat "$pending_file")]"
printf 'ok %s\n' "$name"

name="a login since the record clears it"
out=$(in_lib "$work/after" "$work/host" $((now + 100)) record_at_login "$work/snapshot")
[ -z "$out" ] || fail "$name" "printed [$out]"
[ ! -e "$pending_file" ] || fail "$name" "left [$(cat "$pending_file")]"
printf 'ok %s\n' "$name"

name="a value the snapshot lacks counts as changed"
: >"$work/empty"
out=$(in_lib "$work/after" "$work/host" $((now - 100)) record_at_login "$work/empty")
[ "$out" = "$(printf 'NSGlobalDomain KeyRepeat\ncom.example.host Mode')" ] || fail "$name" "printed [$out]"
printf 'ok %s\n' "$name"

name="an undatable record is carried whole"
printf 'applied\tsoon\nold.domain Key\n' >"$pending_file"
in_lib "$work/after" "$work/host" 0 snapshot_defaults "$work/expected.json" "$work/snapshot"
out=$(in_lib "$work/after" "$work/host" $((now - 100)) record_at_login "$work/snapshot")
[ "$out" = "old.domain Key" ] || fail "$name" "printed [$out]"
printf 'ok %s\n' "$name"

row() { # name session-start want-status want-detail
  local out status detail code=0
  out=$(env MAC_NO_PROFILE_PATH=1 PATH="$work/bin:$PATH" DEFAULTS_TABLE="$work/after" \
    DEFAULTS_HOST_TABLE="$work/host" XDG_STATE_HOME="$state" usage_json=true \
    MAC_FIXTURE=1 MAC_FIXTURE_ONLY=session MAC_SESSION_START="$2" MAC_EXPECTED="$work/expected.json" \
    bash "$here/../mise-tasks/mac/doctor") || code=$?
  printf '%s\n' "$out" | jq -e . >/dev/null 2>&1 || fail "$1" "doctor printed no JSON: $out"
  status=$(printf '%s\n' "$out" | jq -r '.[] | select(.id == "session") | .status')
  detail=$(printf '%s\n' "$out" | jq -r '.[] | select(.id == "session") | .detail')
  [ "$status" = "$3" ] || fail "$1" "status [$status], want [$3] ($out)"
  [ "$detail" = "$4" ] || fail "$1" "detail [$detail], want [$4]"
  if [ "$3" = ok ]; then
    [ "$code" -eq 0 ] || fail "$1" "exit $code, want 0"
  else
    [ "$code" -eq 1 ] || fail "$1" "exit $code, want 1"
  fi
  printf 'ok %s\n' "$1"
}

rm -f "$pending_file"
row "doctor: nothing recorded" 100 ok "no setting waits for a login"
printf 'applied\t200\nNSGlobalDomain KeyRepeat\ncom.example.host Mode\n' >"$pending_file"
row "doctor: applied this session" 100 warn \
  "log out and back in to finish: NSGlobalDomain KeyRepeat, com.example.host Mode (mac apply changed them this session)"
row "doctor: applied before this session" 300 ok "no setting waits for a login"
# A login in the same second as the apply read the new values.
row "doctor: applied as this session began" 200 ok "no setting waits for a login"
row "doctor: no session start" none unknown \
  "cannot tell whether a setting waits for a login: no loginwindow start time for this user"
unreadable="cannot tell whether a setting waits for a login: $pending_file is unreadable or has no applied stamp; the next mac apply rewrites it"
printf 'garbage\n' >"$pending_file"
row "doctor: a record with no stamp" 100 unknown "$unreadable"
# Root reads a 000 file anyway, so this case means something only for the
# ordinary user the task runs as.
if [ "$(id -u)" -ne 0 ]; then
  printf 'applied\t200\nNSGlobalDomain KeyRepeat\n' >"$pending_file"
  chmod 000 "$pending_file"
  row "doctor: a record it cannot read" 100 unknown "$unreadable"
  chmod 600 "$pending_file"
fi

printf 'ok at-login\n'
