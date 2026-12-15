#!/usr/bin/env bash
# The doctor apps and login rows against fixture app directories, a brew stub
# that prints `brew info --installed --cask --json=v2`, a plutil stub and
# login items dump fixtures. Apps: each owner (cask app, target, suite, delete
# path, quit ID, App Store receipt, Apple, manual-apps.nix) is accepted,
# anything else warns with its name in `items`, and a listed name that is not
# installed warns. Login: only this user's enabled app records are listed,
# one whose app is gone warns, fresh dumps pass, and a dump that is missing,
# unreadable, unparsable or older than the BTM store is unknown.
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

fail() {
  printf 'FAIL %s: %s\n' "$1" "$2" >&2
  exit 1
}

: "${MAC_GENERATED_EXPECTED:?set MAC_GENERATED_EXPECTED to the generated expected.json}"
jq -e '.manualApps | type == "array" and length > 0' "$MAC_GENERATED_EXPECTED" >/dev/null ||
  fail "fixture" "expected.json lacks the manual-apps.nix names"
expected=$work/expected.json
manual_apps() { # name...
  jq '.manualApps = $ARGS.positional' "$MAC_GENERATED_EXPECTED" --args "$@" >"$expected"
}

system=$work/Applications
user=$work/home/Applications
mkdir -p "$system" "$user" "$work/bin"

# An app is a directory whose Info.plist holds its bundle ID as plain text,
# which the plutil stub prints.
app() { # dir name id [receipt]
  mkdir -p "$1/$2.app/Contents"
  printf '%s' "$3" >"$1/$2.app/Contents/Info.plist"
  if [ -n "${4:-}" ]; then mkdir -p "$1/$2.app/Contents/_MASReceipt"; fi
}
cat >"$work/bin/plutil" <<'EOF'
#!/usr/bin/env bash
[ "$1 $2 $3" = "-extract CFBundleIdentifier raw" ] || exit 2
cat "$4"
EOF
cat >"$work/bin/brew" <<'EOF'
#!/usr/bin/env bash
[ "$*" = "info --installed --cask --json=v2" ] || exit 2
[ -z "${STUB_BREW_FAILS:-}" ] || exit 1
cat "$STUB_CASK_INFO"
EOF
chmod +x "$work/bin/plutil" "$work/bin/brew"
cat >"$work/cask-info.json" <<'EOF'
{ "formulae": [], "casks": [
  { "token": "plain", "artifacts": [ { "app": ["Plain.app"] }, { "zap": [ { "trash": "~/x" } ] } ] },
  { "token": "renamed", "artifacts": [ { "app": ["Source.app", { "target": "Renamed.app" }] } ] },
  { "token": "suite", "artifacts": [ { "suite": ["Suite Folder"] }, { "app": ["Nested/Inner.app"] } ] },
  { "token": "installer", "artifacts": [
    { "uninstall": [ { "delete": ["/Applications/Installed.app", "/Library/Other"] } ] },
    { "installer": [ { "script": { "executable": "x" } } ] } ] },
  { "token": "pkg", "artifacts": [
    { "uninstall": [ { "quit": "com.example.pkg", "pkgutil": "com.example.pkg" } ] },
    { "pkg": ["Pkg.pkg"] } ] },
  { "token": "quits", "artifacts": [ { "uninstall": [ { "quit": ["com.example.one", "com.example.two"] } ] } ] }
] }
EOF
printf 'not json\n' >"$work/broken.json"

app "$system" Plain com.example.plain
app "$system" Renamed com.example.renamed
app "$system" Inner com.example.inner
app "$system" Installed com.example.installed
app "$system" "Pkg App" com.example.pkg
app "$user" Two com.example.two
app "$system" Store com.example.store receipt
app "$system" Safari com.apple.Safari
app "$system" "Hand Made" com.example.hand
# A Finder alias, not a bundle: it is no app of its own, but it keeps a
# listed name installed.
printf 'alias' >"$user/Alias Tool.app"

row() { # id name want-status want-detail want-items-json [env...]
  local id=$1 name=$2 want_status=$3 want_detail=$4 want_items=$5 out code=0 status detail items
  shift 5
  out=$(env MAC_NO_PROFILE_PATH=1 HOME="$work/home" MAC_BREW="$work/bin/brew" MAC_PLUTIL="$work/bin/plutil" \
    MAC_APP_DIRS="$(printf '%s\n%s' "$system" "$user")" STUB_CASK_INFO="$work/cask-info.json" \
    MAC_LOGIN_ITEMS_STORE_DIR="$work/no-store" "$@" \
    usage_json=true MAC_FIXTURE=1 MAC_FIXTURE_ONLY="$id" MAC_EXPECTED="$expected" \
    bash "$here/../mise-tasks/mac/doctor") || code=$?
  status=$(printf '%s\n' "$out" | jq -r --arg id "$id" '.[] | select(.id == $id) | .status')
  detail=$(printf '%s\n' "$out" | jq -r --arg id "$id" '.[] | select(.id == $id) | .detail')
  items=$(printf '%s\n' "$out" | jq -c --arg id "$id" '.[] | select(.id == $id) | .items')
  [ "$status" = "$want_status" ] || fail "$name" "status [$status], want [$want_status] ($out)"
  [ "$detail" = "$want_detail" ] || fail "$name" "detail [$detail], want [$want_detail]"
  [ "$items" = "$want_items" ] || fail "$name" "items [$items], want [$want_items]"
  if [ "$want_status" = ok ]; then
    [ "$code" -eq 0 ] || fail "$name" "exit $code, want 0"
  else
    [ "$code" -eq 1 ] || fail "$name" "exit $code, want 1"
  fi
  printf 'ok %s\n' "$name"
}

remedy="declare a cask, or list or drop the app in modules/home/mac/manual-apps.nix"

manual_apps "Hand Made" "Alias Tool"
row apps "every app has an owner" ok \
  "9 apps, each from a declared cask, the App Store, Apple or manual-apps.nix" null

app "$system" "Stray, Inc" com.example.stray
app "$user" Loose ""
row apps "undeclared apps" warn "not declared: Stray, Inc, Loose; $remedy" '["Stray, Inc","Loose"]'
rm -rf "$system/Stray, Inc.app" "$user/Loose.app"

manual_apps "Hand Made" "Alias Tool" "Gone App"
row apps "a listed app that is not installed" warn \
  "listed in manual-apps.nix but not installed: Gone App; $remedy" '[]'

manual_apps "Alias Tool" "Gone App"
row apps "both" warn \
  "not declared: Hand Made; listed in manual-apps.nix but not installed: Gone App; $remedy" '["Hand Made"]'

manual_apps "Hand Made" "Alias Tool"
row apps "brew missing" unknown "brew missing at $work/bin/no-brew" null MAC_BREW="$work/bin/no-brew"
row apps "brew info fails" unknown "brew info --installed --cask failed" null STUB_BREW_FAILS=1
row apps "brew info prints no JSON" unknown "brew info --installed --cask printed no readable JSON" null \
  STUB_CASK_INFO="$work/broken.json"
# Valid JSON in a shape the read cannot walk is unknown too, never a scan
# against half a list.
printf '%s\n' '{"casks":[{"artifacts":[{"uninstall":5}]}]}' >"$work/bad-uninstall.json"
row apps "an uninstall stanza is not a list" unknown \
  "brew info --installed --cask printed no readable JSON" null STUB_CASK_INFO="$work/bad-uninstall.json"

# --- login ---

uid=$(id -u)
other=$((uid + 1))
mkdir -p "$work/home/Applications/Here.app"
cat >"$work/btm-ok.txt" <<EOF
========================
 Records for UID $other : FFFF
========================

 #1:
                 UUID: 1
                 Name: Someone Else
                 Type: app (0x2)
          Disposition: [enabled, allowed, notified] (0xb)
                  URL: /Applications/Elsewhere.app

========================
 Records for UID $uid : AAAA
========================

 #1:
                 UUID: 2
                 Name: Here
       Developer Name: Here Inc
                 Type: app (0x2)
          Disposition: [enabled, allowed, notified] (0xb)
           Identifier: 2.com.example.here
                  URL: /Users/$uid/Applications/Here.app
  Embedded Item Identifiers:
    #1: 4.com.example.here.helper

 #2:
                 UUID: 3
                 Name: Off
                 Type: app (0x2)
          Disposition: [disabled, allowed, not notified] (0x2)
                  URL: /Applications/Off.app

 #3:
                 UUID: 4
                 Name: Helper
                 Type: login item (0x4)
          Disposition: [enabled, allowed, notified] (0xb)
                  URL: Contents/Library/LoginItems/Helper.app

 #4:
                 UUID: 5
                 Name: Root Thing
                 Type: app (0x2)
          Disposition: [enabled, allowed, not notified] (0x3)
                  URL: $work
EOF
sed "s|/Users/$uid/Applications/Here.app|/Users/$uid/Applications/Gone.app|" "$work/btm-ok.txt" >"$work/btm-gone.txt"
grep -v "Records for UID $uid" "$work/btm-ok.txt" >"$work/btm-none.txt"
mkdir -p "$work/not-a-dump" "$work/empty-store"
store=$work/btm-store
mkdir -p "$store"
store_file=$store/BackgroundItems-v18.btm
printf 'store\n' >"$store_file"
touch -t 202601010000 "$store_file"
fresh_dump=$work/btm-fresh.txt
cp "$work/btm-ok.txt" "$fresh_dump"
touch -t 202601010001 "$fresh_dump"
stale_dump=$work/btm-stale.txt
cp "$work/btm-ok.txt" "$stale_dump"
touch -t 202512312359 "$stale_dump"
mkdir -p "$work/fail-awk"
cat >"$work/fail-awk/awk" <<'EOF'
#!/usr/bin/env bash
exit 2
EOF
chmod +x "$work/fail-awk/awk"
# stat fails for the one path STUB_STAT_FAIL names and reads every other.
cat >"$work/bin/stat" <<'EOF'
#!/usr/bin/env bash
[ "${!#}" != "${STUB_STAT_FAIL:-}" ] || exit 1
exec /usr/bin/stat "$@"
EOF
chmod +x "$work/bin/stat"

# Doctor reads the dump path from expectations unless the fixture overrides it.
declared_dump=$work/declared-dump.txt
cp "$work/btm-ok.txt" "$declared_dump"
jq --arg dump "$declared_dump" '.loginItemsDump = $dump' "$expected" >"$work/expected-dump.json"
mv "$work/expected-dump.json" "$expected"

row login "enabled apps of this user" ok \
  "2 apps may start at login or run in the background: Here, Root Thing" '["Here","Root Thing"]'
row login "an enabled app that is gone" warn \
  "enabled for apps that are gone: Here ($work/home/Applications/Gone.app); remove them in System Settings → General → Login Items" \
  '["Here","Root Thing"]' MAC_LOGIN_ITEMS_DUMP="$work/btm-gone.txt"
row login "no records for this user" unknown "login items dump at $work/btm-none.txt has no records for this user" null \
  MAC_LOGIN_ITEMS_DUMP="$work/btm-none.txt"
row login "dump missing" unknown "no login items dump at $work/absent.txt: mac apply writes it" null \
  MAC_LOGIN_ITEMS_DUMP="$work/absent.txt"
row login "dump is not a regular file" unknown "no login items dump at $work/not-a-dump: mac apply writes it" null \
  MAC_LOGIN_ITEMS_DUMP="$work/not-a-dump"
# Root reads a 000 file anyway, so the unreadable case only means something
# for the ordinary user the task runs as.
if [ "$(id -u)" -ne 0 ]; then
  unreadable_dump=$work/btm-unreadable.txt
  cp "$work/btm-ok.txt" "$unreadable_dump"
  chmod 000 "$unreadable_dump"
  row login "dump is not readable" unknown "no login items dump at $unreadable_dump: mac apply writes it" null \
    MAC_LOGIN_ITEMS_DUMP="$unreadable_dump"
  chmod 600 "$unreadable_dump"
else
  printf 'skip dump is not readable: root reads a mode 000 file\n'
fi
row login "dump cannot be parsed" unknown "could not parse the login items dump at $work/btm-ok.txt" null \
  MAC_LOGIN_ITEMS_DUMP="$work/btm-ok.txt" PATH="$work/fail-awk:$PATH"
row login "fresh dump" ok \
  "2 apps may start at login or run in the background: Here, Root Thing" '["Here","Root Thing"]' \
  MAC_LOGIN_ITEMS_DUMP="$fresh_dump" MAC_LOGIN_ITEMS_STORE_DIR="$store"
row login "stale dump" unknown \
  "login items dump at $stale_dump is older than the Background Task Management store: the login-items-dump daemon has not refreshed it" null \
  MAC_LOGIN_ITEMS_DUMP="$stale_dump" MAC_LOGIN_ITEMS_STORE_DIR="$store"
row login "store has no btm file" ok \
  "2 apps may start at login or run in the background: Here, Root Thing" '["Here","Root Thing"]' \
  MAC_LOGIN_ITEMS_DUMP="$stale_dump" MAC_LOGIN_ITEMS_STORE_DIR="$work/empty-store"
row login "store time unreadable" unknown "could not read the modification time of $store_file" null \
  MAC_LOGIN_ITEMS_DUMP="$fresh_dump" MAC_LOGIN_ITEMS_STORE_DIR="$store" \
  MAC_STAT="$work/bin/stat" STUB_STAT_FAIL="$store_file"
row login "dump time unreadable" unknown \
  "could not read the modification time of the login items dump at $fresh_dump" null \
  MAC_LOGIN_ITEMS_DUMP="$fresh_dump" MAC_LOGIN_ITEMS_STORE_DIR="$store" \
  MAC_STAT="$work/bin/stat" STUB_STAT_FAIL="$fresh_dump"

printf 'ok doctor apps\n'
