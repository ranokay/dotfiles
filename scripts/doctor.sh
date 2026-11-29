#!/usr/bin/env bash
# mac-doctor — ten checks over the parts Nix cannot see: PATH, bundle IDs,
# Homebrew drift, rc contamination, live defaults, agent config, the Nix
# daemon, disk, manual state and stale installers.
#
# Exit codes: 0 clean, 1 findings, 2 error.
set -euo pipefail

DOTFILES="${MAC_DOTFILES:-$HOME/dotfiles}"
JSON=0
[ "${1:-}" = "--json" ] && JSON=1

report=$(mktemp)
trap 'rm -f "$report"' EXIT

record() { # id status detail
  jq -cn --arg id "$1" --arg status "$2" --arg detail "$3" \
    '{ id: $id, status: $status, detail: $detail }' >>"$report"
}
ok() { record "$1" ok "$2"; }
warn() { record "$1" warn "$2"; }
fail() { record "$1" fail "$2"; }

# 1 — PATH shadowing --------------------------------------------------------
check_path() {
  local dirs=() d name shadowed=()
  IFS=: read -ra dirs <<<"$PATH"
  for d in "${dirs[@]}"; do
    case "$d" in
      /run/current-system/sw/bin | /nix/var/nix/profiles/default/bin | "$HOME/.nix-profile/bin" | "$HOME/.local/bin" | /nix/store/*) continue ;;
    esac
    [ -d "$d" ] || continue
    for name in "$d"/*; do
      [ -x "$name" ] || continue
      name=$(basename "$name")
      if [ -x "/run/current-system/sw/bin/$name" ]; then
        shadowed+=("$d/$name")
      fi
    done
  done
  if [ ${#shadowed[@]} -eq 0 ]; then
    ok path "no command in PATH shadows the system profile"
  else
    warn path "${#shadowed[@]} shadowed: ${shadowed[*]:0:5}"
  fi
}

# 2 — duplicate bundle IDs --------------------------------------------------
check_bundles() {
  local apps=() root dupes
  for root in /Applications "$HOME/Applications" /run/current-system/Applications /nix/var/nix/profiles/default/Applications; do
    [ -d "$root" ] || continue
    while IFS= read -r app; do apps+=("$app"); done < <(find "$root" -maxdepth 2 -name '*.app' -type d 2>/dev/null)
  done
  [ ${#apps[@]} -eq 0 ] && {
    ok bundles "no applications found"
    return
  }
  dupes=$(for app in "${apps[@]}"; do
    defaults read "$app/Contents/Info" CFBundleIdentifier 2>/dev/null || true
  done | sort | uniq -d)
  if [ -z "$dupes" ]; then
    ok bundles "${#apps[@]} applications, no duplicate bundle IDs"
  else
    fail bundles "duplicate bundle IDs: $(echo "$dupes" | tr '\n' ' ')"
  fi
}

# 3 — Homebrew drift --------------------------------------------------------
check_brew() {
  local brew=/opt/homebrew/bin/brew outdated
  if [ ! -x "$brew" ]; then
    warn brew "brew missing at $brew"
    return
  fi
  outdated=$("$brew" outdated --quiet 2>/dev/null | wc -l | tr -d ' ')
  if [ "$outdated" -eq 0 ]; then
    ok brew "no outdated packages"
  else
    warn brew "$outdated outdated package(s); casks are owned by the flake"
  fi
}

# 4 — shell rc contamination ------------------------------------------------
check_rc() {
  local file hits=()
  for file in "$HOME/.zshrc" "$HOME/.zshenv" "$HOME/.zprofile" "$HOME/.bashrc" "$HOME/.bash_profile" "$HOME/.profile"; do
    [ -e "$file" ] || continue
    [ -L "$file" ] && continue # Home Manager owns it
    if grep -qE '(^|[[:space:]])(export[[:space:]]+)?PATH=' "$file" 2>/dev/null; then
      hits+=("$file")
    fi
  done
  if [ ${#hits[@]} -eq 0 ]; then
    ok rc "no unmanaged rc file edits PATH"
  else
    fail rc "PATH edited outside Home Manager: ${hits[*]}"
  fi
}

# 5 — defaults drift --------------------------------------------------------
check_defaults() {
  local drift=() got
  want_bool() { # domain key want
    got=$(defaults read "$1" "$2" 2>/dev/null || echo missing)
    [ "$got" = "$3" ] || drift+=("$1.$2=$got")
  }
  want_str() { # domain key want
    got=$(defaults read "$1" "$2" 2>/dev/null || echo missing)
    [ "$got" = "$3" ] || drift+=("$1.$2=$got")
  }
  want_str com.apple.dock orientation bottom
  want_bool com.apple.dock autohide 1
  want_bool com.apple.finder AppleShowAllExtensions 1
  want_bool com.apple.finder ShowPathbar 1
  want_str com.apple.screencapture type png
  if [ ${#drift[@]} -eq 0 ]; then
    ok defaults "spot-checked keys match the flake"
  else
    warn defaults "drifted: ${drift[*]}"
  fi
}

# 6 — agent config ownership ------------------------------------------------
check_agents() {
  local findings=() file
  # Carve-outs must stay ordinary files: app-owned state, never a symlink.
  for file in "$HOME/.claude.json" "$HOME/.codex/config.toml"; do
    [ -e "$file" ] || continue
    [ -L "$file" ] && findings+=("$file is a symlink")
  done
  # Files Home Manager owns must be symlinks into the store.
  file="$HOME/.claude/settings.json"
  if [ -e "$file" ] && [ ! -L "$file" ]; then
    findings+=("$file is not managed")
  fi
  if [ ${#findings[@]} -eq 0 ]; then
    ok agents "agent config split is intact"
  else
    warn agents "${findings[*]}"
  fi
}

# 7 — Nix health ------------------------------------------------------------
check_nix() {
  local findings=()
  nix store ping >/dev/null 2>&1 || findings+=("store unreachable")
  pgrep -qx determinate-nixd || findings+=("determinate-nixd not running")
  [ -w /nix ] || findings+=(" /nix not writable")
  [ -f "$DOTFILES/flake.lock" ] || findings+=("no flake.lock")
  if [ ${#findings[@]} -eq 0 ]; then
    ok nix "store reachable, daemon up, flake pinned"
  else
    fail nix "${findings[*]}"
  fi
}

# 8 — disk and caches -------------------------------------------------------
check_disk() {
  local free store
  free=$(df -g / | awk 'NR==2 { print $4 }')
  store=$(du -sh /nix/store 2>/dev/null | awk '{ print $1 }')
  if [ "$free" -lt 10 ]; then
    fail disk "${free} GiB free, /nix/store ${store}"
  elif [ "$free" -lt 25 ]; then
    warn disk "${free} GiB free, /nix/store ${store}"
  else
    ok disk "${free} GiB free, /nix/store ${store}"
  fi
}

# 9 — manual state ----------------------------------------------------------
check_manual() {
  local findings=()
  fdesetup status 2>/dev/null | grep -q 'FileVault is On' || findings+=("FileVault off")
  xcode-select -p >/dev/null 2>&1 || findings+=("no Xcode CLT")
  [ -d "/Applications/1Password.app" ] || findings+=("1Password not installed")
  [ -f "$HOME/.ssh/id_ed25519.pub" ] || findings+=("no SSH key")
  if [ ${#findings[@]} -eq 0 ]; then
    ok manual "FileVault, CLT, 1Password and SSH key present"
  else
    warn manual "${findings[*]}"
  fi
}

# 10 — stale installers -----------------------------------------------------
check_installers() {
  local count
  count=$(find "$HOME/Downloads" -maxdepth 1 \( -name '*.dmg' -o -name '*.pkg' \) -mtime +30 2>/dev/null | wc -l | tr -d ' ')
  if [ "$count" -eq 0 ]; then
    ok installers "no stale installers in ~/Downloads"
  else
    warn installers "$count installer(s) older than 30 days"
  fi
}

check_path
check_bundles
check_brew
check_rc
check_defaults
check_agents
check_nix
check_disk
check_manual
check_installers

if [ "$JSON" -eq 1 ]; then
  jq -s '.' "$report"
else
  printf '%-10s %-6s %s\n' "check" "state" "detail"
  jq -rs '.[] | "\(.id)\t\(.status)\t\(.detail)"' "$report" |
    while IFS=$'\t' read -r id status detail; do
      printf '%-10s %-6s %s\n' "$id" "$status" "$detail"
    done
  printf '\n'
  jq -rs '"\(map(select(.status=="ok"))|length) ok, \(map(select(.status=="warn"))|length) warn, \(map(select(.status=="fail"))|length) fail"' "$report"
fi

if jq -se 'any(.status != "ok")' "$report" >/dev/null; then
  exit 1
fi
exit 0
