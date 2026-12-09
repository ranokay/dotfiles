#!/usr/bin/env bash
# The doctor xcode row against a fixture Xcode.app whose xcodebuild is a stub,
# and a stub xcode-select. No Xcode is ok; a selected Xcode with its system
# components installed is ok; another selection or stale components warn,
# naming each.
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

fail() {
  printf 'FAIL %s: %s\n' "$1" "$2" >&2
  exit 1
}

: "${MAC_GENERATED_EXPECTED:?set MAC_GENERATED_EXPECTED to the generated expected.json}"
jq -e '.xcode | type == "string" and endswith(".app")' "$MAC_GENERATED_EXPECTED" >/dev/null ||
  fail "fixture" "expected.json lacks an .xcode app path"
app=$work/Xcode.app
developer=$app/Contents/Developer
expected=$work/expected.json
jq --arg app "$app" '.xcode = $app' "$MAC_GENERATED_EXPECTED" >"$expected"

mkdir -p "$work/bin"
cat >"$work/bin/xcode-select" <<'EOF'
#!/usr/bin/env bash
[ "$*" = -p ] || exit 2
[ -z "${STUB_SELECT_FAILS:-}" ] || exit 1
printf '%s\n' "$STUB_SELECTED"
EOF
chmod +x "$work/bin/xcode-select"

row() { # name want-status want-detail [env...]
  local name=$1 want_status=$2 want_detail=$3 out code=0 status detail
  shift 3
  out=$(env MAC_NO_PROFILE_PATH=1 MAC_XCODE_SELECT="$work/bin/xcode-select" "$@" \
    usage_json=true MAC_FIXTURE=1 MAC_FIXTURE_ONLY=xcode MAC_EXPECTED="$expected" \
    bash "$here/../mise-tasks/mac/doctor") || code=$?
  status=$(printf '%s\n' "$out" | jq -r '.[] | select(.id == "xcode") | .status')
  detail=$(printf '%s\n' "$out" | jq -r '.[] | select(.id == "xcode") | .detail')
  [ "$status" = "$want_status" ] || fail "$name" "status [$status], want [$want_status] ($out)"
  [ "$detail" = "$want_detail" ] || fail "$name" "detail [$detail], want [$want_detail]"
  if [ "$want_status" = ok ]; then
    [ "$code" -eq 0 ] || fail "$name" "exit $code, want 0"
  else
    [ "$code" -eq 1 ] || fail "$name" "exit $code, want 1"
  fi
  printf 'ok %s\n' "$name"
}

row "no Xcode" ok "no Xcode at $app; the Command Line Tools serve"
mkdir -p "$app/Contents"
row "Xcode without its Developer directory" warn "$app has no Contents/Developer; reinstall Xcode"

# The stub xcodebuild answers -checkFirstLaunchStatus with $STUB_FIRST_LAUNCH.
mkdir -p "$developer/usr/bin"
cat >"$developer/usr/bin/xcodebuild" <<'EOF'
#!/usr/bin/env bash
[ "$*" = -checkFirstLaunchStatus ] || exit 2
exit "${STUB_FIRST_LAUNCH:-0}"
EOF
chmod +x "$developer/usr/bin/xcodebuild"

row "selected and installed" ok "$app is selected and its system components are installed" \
  STUB_SELECTED="$developer"
row "selected with a trailing slash" ok "$app is selected and its system components are installed" \
  STUB_SELECTED="$developer/"
row "xcode-select fails" warn \
  "xcode-select -p failed; mac apply selects Xcode and runs its first launch" \
  STUB_SELECT_FAILS=1
row "stale components" warn \
  "its system components are missing or stale; mac apply selects Xcode and runs its first launch" \
  STUB_SELECTED="$developer" STUB_FIRST_LAUNCH=1
row "the Command Line Tools selected" warn \
  "xcode-select points at /Library/Developer/CommandLineTools; mac apply selects Xcode and runs its first launch" \
  STUB_SELECTED=/Library/Developer/CommandLineTools
row "both" warn \
  "xcode-select points at nothing; its system components are missing or stale; mac apply selects Xcode and runs its first launch" \
  STUB_SELECTED= STUB_FIRST_LAUNCH=1

printf 'ok doctor xcode\n'
