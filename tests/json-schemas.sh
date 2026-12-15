#!/usr/bin/env bash
# The mac JSON contract: the schemas in docs/schemas hold the generated
# inventory, doctor, status and updates output from the task fixtures, and
# every example docs/json.md shows, so a renamed or retyped field and a
# stale example cannot pass the gate. macbar copies the schemas verbatim.
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
task=$here/../mise-tasks/mac
schemas=$here/../docs/schemas
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

: "${MAC_GENERATED_INVENTORY:?set MAC_GENERATED_INVENTORY to the generated inventory.json}"
: "${MAC_GENERATED_EXPECTED:?set MAC_GENERATED_EXPECTED to the generated expected.json}"

fail() {
  printf 'FAIL %s: %s\n' "$1" "$2" >&2
  exit 1
}

valid() { # name schema document
  check-jsonschema --schemafile "$2" "$3" ||
    fail "$1" "does not match $2"
}

# The inventory Home Manager generates, through the task macbar runs.
MAC_NO_PROFILE_PATH=1 MAC_INVENTORY="$MAC_GENERATED_INVENTORY" usage_json=true \
  bash "$task/inventory" >"$work/inventory.json"
valid inventory "$schemas/inventory.schema.json" "$work/inventory.json"

# status reads one checkout, the running system and the disk; the stubs and
# repository are the ones tests/mac-status.sh uses.
bin=$work/bin
mkdir -p "$bin"
cat >"$bin/df" <<EOF
#!/usr/bin/env bash
printf 'Filesystem 1024-blocks Used Available Capacity Mounted on\n'
printf '/dev/fixture 104857600 20971520 83886080 20%% %s\n' "\${!#}"
EOF
cat >"$bin/du" <<EOF
#!/usr/bin/env bash
printf '7.0G\t%s\n' "\${!#}"
EOF
chmod +x "$bin/df" "$bin/du"
cat >"$bin/scutil" <<'EOF'
#!/usr/bin/env bash
printf 'fixture\n'
EOF
chmod +x "$bin/scutil"

repo=$work/repo
mkdir -p "$repo"
git -C "$repo" init -q
printf '{}\n' >"$repo/flake.lock"
git -C "$repo" add flake.lock
git -C "$repo" -c user.name=test -c user.email=test@example.com \
  -c commit.gpgsign=false commit -q -m lock

env MAC_NO_PROFILE_PATH=1 GIT_CEILING_DIRECTORIES="$work" PATH="$bin:$PATH" \
  MAC_DOTFILES="$repo" usage_json=true \
  bash "$task/status" >"$work/status.json"
valid status "$schemas/status.schema.json" "$work/status.json"

# updates asks a gh stub and compares the checkout against main, as
# tests/mac-updates.sh does; the running system records the checkout's HEAD.
running=$work/running
mkdir -p "$running"
printf '{"configurationRevision":"%s"}\n' "$(git -C "$repo" rev-parse HEAD)" \
  >"$running/darwin-version.json"
git -C "$repo" remote add origin git@github.com:owner/dotfiles.git
cat >"$work/gh" <<'EOF'
#!/usr/bin/env bash
case "$1" in
  pr) printf '[]\n' ;;
  api) printf '0\n' ;;
  *) exit 2 ;;
esac
EOF
chmod +x "$work/gh"

env MAC_NO_PROFILE_PATH=1 GIT_CEILING_DIRECTORIES="$work" MAC_GH="$work/gh" \
  PATH="$bin:$PATH" MAC_DOTFILES="$repo" MAC_RUNNING_SYSTEM="$running" \
  usage_json=true bash "$task/updates" >"$work/updates.json"
valid updates "$schemas/updates.schema.json" "$work/updates.json"

# doctor reads the generated expectations and one fixture check. The login
# stub names an installed app under a scratch HOME, so the row carries
# `items` as well as the required fields and no fixture touches the caller's
# home.
uid=$(id -u)
home=$work/home
mkdir -p "$home/Applications/Fixture.app"
cat >"$work/btm" <<EOF
========================
 Records for UID $uid : AAAA
========================

 #1:
                 UUID: 2
                 Name: Fixture
                 Type: app (0x2)
          Disposition: [enabled, allowed, notified] (0xb)
                  URL: $home/Applications/Fixture.app
EOF
cat >"$work/sfltool" <<EOF
#!/usr/bin/env bash
case "\${1:-}" in
  dumpbtm) ;;
  *)
    printf 'sfltool stub: unexpected call: %s\n' "\$*" >&2
    exit 2
    ;;
esac
cat "$work/btm"
EOF
chmod +x "$work/sfltool"

status=0
env MAC_NO_PROFILE_PATH=1 MAC_FIXTURE=1 MAC_FIXTURE_ONLY=login HOME="$home" \
  PATH="$bin:$PATH" MAC_SFLTOOL="$work/sfltool" \
  MAC_EXPECTED="$MAC_GENERATED_EXPECTED" usage_json=true \
  bash "$task/doctor" >"$work/doctor.json" || status=$?
# 1 is a warn or fail row, which the schema still validates; 2 is no run.
[ "$status" -le 1 ] || fail doctor "exit $status"
valid doctor "$schemas/doctor.schema.json" "$work/doctor.json"

# Every ```json example belongs to the section above it, so its schema is
# the section's; an example without one fails instead of going unchecked.
mkdir -p "$work/docs"
fences=$(grep -Eic '^```[[:space:]]*json([[:space:]]|$)' "$here/../docs/json.md" || true)
awk -v out="$work/docs" '
  /^##[[:space:]]/ { section = $2; next }
  tolower($0) ~ /^```[[:space:]]*json([[:space:]]|$)/ {
    file = sprintf("%s/%02d.json", out, ++n)
    print section > (file ".section")
    inblock = 1
    next
  }
  inblock && /^```[[:space:]]*$/ { inblock = 0; close(file); next }
  inblock { print > file }
  END { if (inblock) exit 3; if (n == 0) exit 4 }
' "$here/../docs/json.md" || fail docs "docs/json.md has an unterminated or no JSON block"
examples=0
for example in "$work"/docs/*.json; do
  [ -e "$example" ] || fail docs "docs/json.md has no JSON example"
  examples=$((examples + 1))
  section=$(cat "$example.section")
  schema=$schemas/$section.schema.json
  [ -f "$schema" ] || fail docs "no schema for the $section example in docs/json.md"
  valid "docs $section" "$schema" "$example"
done
[ "$examples" -eq "$fences" ] ||
  fail docs "docs/json.md has $fences JSON examples but $examples were extracted"

printf 'ok json schemas\n'
