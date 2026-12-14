#!/usr/bin/env bash
# mac inventory prints the generated inventory: --json passes the document
# through, the text output counts each section by source, area or kind, and
# a missing or foreign file is an error. The generated inventory itself names
# repository files, never store paths, and keeps the documented shape.
# [#83]
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
task=$here/../mise-tasks/mac/inventory
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
: "${MAC_GENERATED_INVENTORY:?set MAC_GENERATED_INVENTORY to the generated inventory.json}"

fail() {
  printf 'FAIL %s: %s\n' "$1" "$2" >&2
  exit 1
}

# mise sets usage_json from this flag, so run() below stands in for --json.
grep -q '^#USAGE flag "--json"' "$task" || fail usage "the task declares no --json flag"

run() { # inventory [usage_json]
  MAC_NO_PROFILE_PATH=1 MAC_INVENTORY="$1" usage_json="${2:-false}" bash "$task"
}

fixture=$scratch/inventory.json
cat >"$fixture" <<'EOF'
{
  "version": 1,
  "apps": [
    { "name": "warp", "kind": "app", "source": "cask" },
    { "name": "zed", "kind": "app", "source": "cask" },
    { "name": "bat", "kind": "package", "source": "nixpkgs" }
  ],
  "settings": [
    { "option": "system.defaults.dock.autohide", "area": "Dock", "why": "Space for windows." },
    { "option": "system.defaults.dock.tilesize", "area": "Dock", "why": null },
    { "option": "programs.nix-plist-manager.options.applications.systemSettings.appleIntelligenceAndSiri.siri.enable", "area": "Apple Intelligence & Siri", "why": null }
  ],
  "agents": [
    { "name": "claude-code", "version": "2.1.0" },
    { "name": "codex", "version": null }
  ],
  "mcpServers": [
    { "name": "context7", "agents": ["claude-code", "codex"] }
  ],
  "services": [
    { "label": "org.nix-community.home.signing-ssh-agent", "declared": true },
    { "label": "sh.atuin.daemon", "declared": false },
    { "label": "dev.kiri.daemon", "declared": false }
  ]
}
EOF

# Text: totals, then the groups largest first; the longest label sets the
# column.
out=$(run "$fixture") || fail text "exit $?"
want='apps and tools               3
  cask                       2
  nixpkgs                    1
settings                     3, 2 without a reason
  Dock                       2
  Apple Intelligence & Siri  1
agents                       2
  claude-code                2.1.0
  codex                      unknown version
mcp servers                  1
  context7                   claude-code, codex
services                     3
  listed by hand             2
  declared                   1'
[ "$out" = "$want" ] || fail text "got:
$out"

# Every setting with a reason drops the count of those without one.
jq '.settings |= map(.why = "A reason.")' "$fixture" >"$scratch/reasoned.json"
run "$scratch/reasoned.json" | grep -qx 'settings                     3' ||
  fail reasoned "a fully reasoned inventory still counts settings without a reason"

# --json is the file itself.
run "$fixture" true >"$scratch/out.json" || fail json "exit $?"
jq -e --slurpfile want "$fixture" '. == $want[0]' "$scratch/out.json" >/dev/null ||
  fail json "the document differs from the file"

# A missing file and a file of another version are errors, with no document.
status=0
out=$(run "$scratch/absent.json" true 2>"$scratch/err") || status=$?
[ "$status" = 2 ] || fail missing "exit $status, want 2"
[ -z "$out" ] || fail missing "printed a document"
grep -q 'no inventory at' "$scratch/err" || fail missing "no reason on stderr"
printf '{"version":2}\n' >"$scratch/v2.json"
status=0
run "$scratch/v2.json" true >/dev/null 2>&1 || status=$?
[ "$status" = 2 ] || fail version "exit $status, want 2"
# A version 1 file without its sections is not an inventory either.
printf '{"version":1}\n' >"$scratch/bare.json"
status=0
run "$scratch/bare.json" >/dev/null 2>&1 || status=$?
[ "$status" = 2 ] || fail sections "exit $status, want 2"

# The generated inventory: no store path anywhere, every item declared by a
# file relative to the repository or by a named input, and every section in
# the documented shape.
generated=$MAC_GENERATED_INVENTORY
[ -f "$generated" ] || fail generated "no file at $generated"
if grep -q '/nix/store/' "$generated"; then
  fail generated "names a store path"
fi
jq -e '
  .version == 1
  and ([.apps[], .agents[], .mcpServers[], .services[]] | all(
    if .file == null then .via | type == "string"
    else .file | type == "string" and (startswith("/") | not) end))
  and (.settings | all(.file | type == "string" and (startswith("/") | not)))
  and (.apps | length > 0 and all(
    (.name | type == "string")
    and (.kind | IN("app", "package", "font", "binary"))
    and (.source | type == "string" and length > 0)
    and (.scope | IN("system", "user"))))
  and (.settings | length > 0 and all(
    (.option | type == "string") and (.area | type == "string")
    and (.file | type == "string") and (.line | type == "number")
    and (.scope | IN("system", "user"))
    and (.writes | all(has("domain") and has("key") and has("value") and has("byHost")))))
  and (.agents | all(.mcp | type == "boolean"))
  and (.mcpServers | all((.transport | IN("http", "stdio")) and (.agents | type == "array")))
  and (.services | all((.label | type == "string")
    and (.scope | IN("system", "user", null))
    and (if .declared == true then .reason == null and .scope != null
      elif .declared == false then .reason | type == "string"
      else false end)))
' "$generated" >/dev/null || fail generated "does not keep the documented shape"
run "$generated" >/dev/null || fail generated "text output exit $?"
# Module plumbing stays out of the Map; programs the configuration enables
# through a module stay in.
plumbing=$(jq -r '.apps[] | select(.name | IN("hm-session-vars.sh", "darwin-rebuild", "bash-interactive", "nix-zsh-completions") or endswith("-completions")) | .name' "$generated")
[ -z "$plumbing" ] || fail generated "lists module plumbing: $(echo "$plumbing" | paste -sd ' ' -)"
jq -e '.apps | any(.name == "atuin")' "$generated" >/dev/null || fail generated "drops atuin, a program the configuration enables"
# Every hand-installed app doctor accepts is in the Map, at its line in the
# list, and nothing else claims that file.
: "${MAC_GENERATED_EXPECTED:?set MAC_GENERATED_EXPECTED to the generated expected.json}"
listed='[.apps[] | select(.file == "modules/home/mac/manual-apps.nix")]'
jq -e "$listed | length > 0" "$generated" >/dev/null || fail generated "lists no app from manual-apps.nix"
jq -e "$listed | all(.kind == \"app\" and .source == \"manual\")" "$generated" >/dev/null ||
  fail generated "lists a manual-apps.nix entry that is not a manual app"
jq -e "$listed | all(.line | type == \"number\")" "$generated" >/dev/null ||
  fail generated "cannot place a manual-apps.nix entry on its line"
jq -e --slurpfile expected "$MAC_GENERATED_EXPECTED" \
  "($listed | map(.name) | sort) == (\$expected[0].manualApps | sort)" "$generated" >/dev/null ||
  fail generated "the manual apps differ from the expectations' manualApps"

# The lists the inventory reads line numbers from by text (casks, App Store
# apps, hand-installed apps and binaries, launchd exceptions) place every
# entry: a declaration whose text moved out of reach would otherwise send
# the Map to the top of the file without saying so.
unplaced=$(jq -r '
  [(.apps[] | select(.source | IN("cask", "app-store", "manual"))),
   (.services[] | select(.declared == false))]
  | map(select(.line | type != "number") | .name // .label // "an unnamed entry") | join(" ")' "$generated") ||
  fail generated "cannot read the apps and services from the generated inventory"
[ -z "$unplaced" ] || fail generated "cannot place these on their line: $unplaced"

echo "mac-inventory: ok"
