#!/usr/bin/env bash
set -euo pipefail

DOTFILES="${MAC_DOTFILES:-$HOME/dotfiles}"
JSON=0
[ "${1:-}" = "--json" ] && JSON=1

report=$(mktemp)
trap 'rm -f "$report"' EXIT

record() {
  jq -cn --arg id "$1" --arg status "$2" --arg detail "$3" \
    '{ id: $id, status: $status, detail: $detail }' >>"$report"
}
ok() { record "$1" ok "$2"; }
warn() { record "$1" warn "$2"; }
fail() { record "$1" fail "$2"; }

check_path() {
  local dir exe name path shadows=() user
  user=$(id -un)
  local nix_dirs=(
    /run/current-system/sw/bin
    "/etc/profiles/per-user/$user/bin"
    /nix/var/nix/profiles/default/bin
  )
  for dir in "${nix_dirs[@]}"; do
    [ -d "$dir" ] || continue
    for exe in "$dir"/*; do
      [ -x "$exe" ] || continue
      name=${exe##*/}
      while IFS= read -r path; do
        case "$path" in
          /nix/store/* | /nix/var/nix/profiles/* | /etc/profiles/* | /run/current-system/* | /bin/* | /usr/bin/* | /sbin/* | /usr/sbin/*) ;;
          *) shadows+=("$name=$path") ;;
        esac
      done < <(type -a -p "$name" 2>/dev/null || true)
    done
  done
  if [ ${#shadows[@]} -eq 0 ]; then
    ok path "no command has a second non-Nix owner"
  else
    mapfile -t shadows < <(printf '%s\n' "${shadows[@]}" | sort -u)
    warn path "${#shadows[@]} duplicate owner(s): ${shadows[*]:0:8}"
  fi
}

check_bundles() {
  local apps=() root app dupes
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
  done | sed '/^$/d' | sort | uniq -d)
  if [ -z "$dupes" ]; then
    ok bundles "${#apps[@]} applications, no duplicate bundle IDs"
  else
    fail bundles "duplicate bundle IDs: $(echo "$dupes" | tr '\n' ' ')"
  fi
}

check_brew() {
  local brew=/opt/homebrew/bin/brew declared installed formulae formula_count missing extra
  if [ ! -x "$brew" ]; then
    warn brew "brew missing at $brew"
    return
  fi
  declared=$(sed -n '/casks = \[/,/\];/p' "$DOTFILES/modules/darwin/homebrew.nix" | grep -o '"[^"]*"' | tr -d '"' | sort -u)
  installed=$("$brew" list --cask 2>/dev/null | sort -u)
  formulae=$("$brew" leaves 2>/dev/null | sort -u)
  formula_count=$(printf '%s\n' "$formulae" | sed '/^$/d' | wc -l | tr -d ' ')
  missing=$(comm -13 <(printf '%s\n' "$installed") <(printf '%s\n' "$declared") | sed '/^$/d')
  extra=$(comm -23 <(printf '%s\n' "$installed") <(printf '%s\n' "$declared") | sed '/^$/d')
  if [ -n "$formulae" ] || [ -n "$missing" ] || [ -n "$extra" ]; then
    warn brew "${formula_count} formula leaf(s); missing casks: ${missing:-none}; undeclared casks: ${extra:-none}"
  else
    ok brew "installed casks match the flake and no formulae remain"
  fi
}

check_rc() {
  local file target hits=()
  for file in "$HOME/.zshrc" "$HOME/.zshenv" "$HOME/.zprofile"; do
    if [ ! -L "$file" ]; then
      hits+=("$file unmanaged")
      continue
    fi
    target=$(readlink "$file")
    case "$target" in
      /nix/store/*) ;;
      *) hits+=("$file -> $target") ;;
    esac
  done
  if grep -q 'brew shellenv' /etc/zshrc 2>/dev/null; then
    hits+=("/etc/zshrc runs brew shellenv")
  fi
  for file in "$HOME/.bashrc" "$HOME/.bash_profile" "$HOME/.profile"; do
    [ -e "$file" ] || continue
    if grep -qE '(^|[[:space:]])(export[[:space:]]+)?PATH=' "$file" 2>/dev/null; then
      hits+=("$file edits PATH")
    fi
  done
  if [ ${#hits[@]} -eq 0 ]; then
    ok rc "shell startup is Home Manager-owned and brew does not rewrite PATH"
  else
    fail rc "${hits[*]}"
  fi
}

want() {
  local domain=$1 key=$2 expected=$3 got
  got=$(defaults read "$domain" "$key" 2>/dev/null || echo missing)
  [ "$got" = "$expected" ] || drift+=("$domain.$key=$got")
}
# Root-only plists cannot be read without sudo; skip instead of reporting
# "missing" and calling a privacy key drift.
want_root() {
  local domain=$1 key=$2 expected=$3 got
  got=$(defaults read "$domain" "$key" 2>/dev/null) || return 0
  [ "$got" = "$expected" ] || drift+=("$domain.$key=$got")
}
want_host() {
  local key=$1 expected=$2 got
  got=$(defaults -currentHost read com.apple.controlcenter "$key" 2>/dev/null || echo missing)
  [ "$got" = "$expected" ] || drift+=("com.apple.controlcenter.$key=$got")
}

check_defaults() {
  local drift=() state stealth signed screenshot_location
  screenshot_location=$(printf '~%s' '/Pictures/Screenshots')
  want NSGlobalDomain com.apple.keyboard.fnState 1
  want NSGlobalDomain KeyRepeat 2
  want NSGlobalDomain InitialKeyRepeat 15
  want NSGlobalDomain ApplePressAndHoldEnabled 0
  want NSGlobalDomain AppleShowScrollBars WhenScrolling
  want NSGlobalDomain AppleWindowTabbingMode always
  want NSGlobalDomain AppleMeasurementUnits Centimeters
  want NSGlobalDomain AppleMetricUnits 1
  want NSGlobalDomain AppleTemperatureUnit Celsius
  want NSGlobalDomain NSDocumentSaveNewDocumentsToCloud 0
  want NSGlobalDomain NSQuitAlwaysKeepsWindows 0
  want com.apple.AppleMultitouchTrackpad Clicking 1
  want com.apple.AppleMultitouchTrackpad TrackpadRightClick 1
  want com.apple.AppleMultitouchTrackpad TrackpadThreeFingerDrag 1
  want com.apple.dock orientation bottom
  want com.apple.dock autohide 1
  want com.apple.dock tilesize 48
  want com.apple.dock magnification 0
  want com.apple.dock minimize-to-application 1
  want com.apple.dock show-recents 0
  want com.apple.dock show-process-indicators 1
  want com.apple.dock mru-spaces 0
  want com.apple.dock scroll-to-open 0
  want com.apple.dock static-only 1
  want com.apple.finder AppleShowAllExtensions 1
  want com.apple.finder AppleShowAllFiles 1
  want com.apple.finder ShowPathbar 1
  want com.apple.finder ShowStatusBar 1
  want com.apple.finder ShowHardDrivesOnDesktop 0
  want com.apple.finder ShowExternalHardDrivesOnDesktop 0
  want com.apple.finder ShowRemovableMediaOnDesktop 0
  want com.apple.finder ShowMountedServersOnDesktop 0
  want com.apple.finder FXEnableExtensionChangeWarning 0
  want com.apple.finder FXPreferredViewStyle Nlsv
  want com.apple.finder FXDefaultSearchScope SCcf
  want com.apple.finder FXRemoveOldTrashItems 1
  want com.apple.finder NewWindowTarget PfHm
  want com.apple.finder QuitMenuItem 1
  want com.apple.finder _FXSortFoldersFirst 1
  want com.apple.finder _FXShowPosixPathInTitle 1
  want com.apple.screencapture type png
  want com.apple.screencapture location "$screenshot_location"
  want com.apple.screencapture disable-shadow 1
  want com.apple.screencapture show-thumbnail 0
  want com.apple.screencapture include-date 1
  want com.apple.screensaver askForPassword 1
  want com.apple.screensaver askForPasswordDelay 0
  want /Library/Preferences/com.apple.loginwindow GuestEnabled 0
  want /Library/Preferences/com.apple.loginwindow DisableConsoleAccess 1
  want /Library/Preferences/com.apple.SoftwareUpdate AutomaticCheckForUpdates 1
  want /Library/Preferences/com.apple.SoftwareUpdate AutomaticallyInstallMacOSUpdates 0
  want /Library/Preferences/com.apple.SoftwareUpdate AutomaticDownload 1
  want /Library/Preferences/com.apple.SoftwareUpdate ConfigDataInstall 1
  want /Library/Preferences/com.apple.SoftwareUpdate CriticalUpdateInstall 1
  want /Library/Preferences/com.apple.commerce AutoUpdate 1
  want com.apple.WindowManager GloballyEnabled 0
  want com.apple.WindowManager AutoHide 0
  want com.apple.WindowManager StandardHideDesktopIcons 0
  want com.apple.WindowManager StageManagerHideWidgets 0
  want com.apple.WindowManager EnableStandardClickToShowDesktop 1
  want com.apple.desktopservices DSDontWriteNetworkStores 1
  want com.apple.desktopservices DSDontWriteUSBStores 1
  want_host BatteryShowPercentage 1
  want com.apple.menuextra.clock Show24Hour 1
  want com.apple.menuextra.clock ShowSeconds 0
  want com.apple.menuextra.clock FlashDateSeparators 0
  want com.apple.assistant.support 'Assistant Enabled' 0
  want com.apple.AdLib allowApplePersonalizedAdvertising 0
  want_root '/Library/Application Support/CrashReporter/DiagnosticMessagesHistory' AutoSubmit 0
  want_root '/Library/Application Support/CrashReporter/DiagnosticMessagesHistory' ThirdPartyDataSubmit 0

  state=$(/usr/libexec/ApplicationFirewall/socketfilterfw --getglobalstate 2>/dev/null || true)
  stealth=$(/usr/libexec/ApplicationFirewall/socketfilterfw --getstealthmode 2>/dev/null || true)
  signed=$(/usr/libexec/ApplicationFirewall/socketfilterfw --getallowsigned 2>/dev/null || true)
  [[ "$state" == *"enabled"* ]] || drift+=("firewall=$state")
  [[ "$stealth" == *"on"* ]] || drift+=("stealth=$stealth")
  [[ "$signed" == *"ENABLED"* ]] || drift+=("signed=$signed")

  if [ ${#drift[@]} -eq 0 ]; then
    ok defaults "declared defaults match the running system"
  else
    warn defaults "${#drift[@]} drifted: ${drift[*]:0:12}"
  fi
}

check_agents() {
  local findings=() file
  for file in "$HOME/.claude.json" "$HOME/.claude/settings.json" "$HOME/.codex/config.toml" "$HOME/.config/opencode/opencode.json"; do
    [ -e "$file" ] || continue
    [ -L "$file" ] && findings+=("$file is a symlink")
  done
  if ! grep -q 'factory' "$DOTFILES/flake.nix" 2>/dev/null; then
    findings+=("Factory home module migration pending")
  fi
  if [ ${#findings[@]} -eq 0 ]; then
    ok agents "mutable agent state is unmanaged and Factory has one writer"
  else
    warn agents "${findings[*]}"
  fi
}

check_nix() {
  local findings=()
  nix store ping >/dev/null 2>&1 || findings+=("store unreachable")
  pgrep -qx determinate-nixd || findings+=("determinate-nixd not running")
  [ -d /nix/store ] || findings+=("/nix/store missing")
  [ -r /nix/store ] || findings+=("/nix/store unreadable")
  [ -f "$DOTFILES/flake.lock" ] || findings+=("no flake.lock")
  if [ ${#findings[@]} -eq 0 ]; then
    ok nix "store reachable, daemon up, flake pinned"
  else
    fail nix "${findings[*]}"
  fi
}

check_disk() {
  local free store cache_kib=0 dir size
  free=$(df -k / | awk 'NR==2 { print int($4 / 1024 / 1024) }')
  store=$(du -sh /nix/store 2>/dev/null | awk '{ print $1 }')
  for dir in "$HOME/.cache/claude" "$HOME/.cache/codex" "$HOME/.cache/opencode" "$HOME/Library/Caches/claude" "$HOME/Library/Caches/codex" "$HOME/Library/Caches/opencode"; do
    [ -d "$dir" ] || continue
    size=$(du -sk "$dir" 2>/dev/null | awk '{ print $1 }')
    cache_kib=$((cache_kib + ${size:-0}))
  done
  if [ "$free" -lt 10 ]; then
    fail disk "${free} GiB free, /nix/store ${store}, agent caches $((cache_kib / 1024)) MiB"
  elif [ "$free" -lt 25 ] || [ "$cache_kib" -gt $((10 * 1024 * 1024)) ]; then
    warn disk "${free} GiB free, /nix/store ${store}, agent caches $((cache_kib / 1024)) MiB"
  else
    ok disk "${free} GiB free, /nix/store ${store}, agent caches $((cache_kib / 1024)) MiB"
  fi
}

check_manual() {
  local findings=()
  fdesetup status 2>/dev/null | grep -q 'FileVault is On' || findings+=("FileVault off")
  xcode-select -p >/dev/null 2>&1 || findings+=("no Xcode CLT")
  [ -d "/Applications/1Password.app" ] || findings+=("1Password not installed")
  [ -f "$HOME/.ssh/id_ed25519_signing" ] || findings+=("no SSH signing key")
  [ -f "$HOME/.ssh/id_ed25519_signing.pub" ] || findings+=("no SSH signing public key")
  [ -f "$HOME/.ssh/allowed_signers" ] || findings+=("no allowed signers")
  grep -q 'pam_tid.so' /etc/pam.d/sudo_local 2>/dev/null || findings+=("Touch ID sudo inactive")
  if [ ${#findings[@]} -eq 0 ]; then
    ok manual "FileVault, CLT, 1Password, SSH signing and Touch ID are present"
  else
    warn manual "${findings[*]}"
  fi
}

check_installers() {
  local dir file name stale=() manual=(
    ardia cua cua-driver cua-microvm-init cua-spacesd-linux-aarch64 cua-vz
    lume tb N_m3u8DL-RE droppykit poetry serena serena-agent serena-hooks warp
    codacy codacy-analysis ocr oxfmt oxlint cmd cmdc command-code commandcode
  )
  local downloads
  for dir in "$HOME/.local/bin" "$HOME/.bun/bin" "$HOME/.opencode/bin"; do
    [ -d "$dir" ] || continue
    for file in "$dir"/*; do
      [ -f "$file" ] || [ -L "$file" ] || continue
      name=${file##*/}
      if [ -x "/etc/profiles/per-user/$(id -un)/bin/$name" ] || [ -x "/run/current-system/sw/bin/$name" ]; then
        stale+=("$name")
      elif [[ " ${manual[*]} " != *" $name "* ]]; then
        stale+=("$name")
      fi
    done
  done
  downloads=$(find "$HOME/Downloads" -maxdepth 1 \( -name '*.dmg' -o -name '*.pkg' \) -mtime +30 2>/dev/null | wc -l | tr -d ' ')
  if [ ${#stale[@]} -eq 0 ] && [ "$downloads" -eq 0 ]; then
    ok installers "no stale loose binaries or old installers"
  else
    mapfile -t stale < <(printf '%s\n' "${stale[@]}" | sort -u)
    warn installers "loose: ${stale[*]:-none}; installers older than 30 days: $downloads"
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
