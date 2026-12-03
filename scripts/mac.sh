#!/usr/bin/env bash
# mac — the only supported way to change this machine's configuration.
#
# Exit codes: 0 clean, 1 drift, 2 error.
set -euo pipefail

# A terminal or Home Manager's activation may start this without Nix on PATH;
# the Nix client lives here.
export PATH="/nix/var/nix/profiles/default/bin:$PATH"

DOTFILES="${MAC_DOTFILES:-$HOME/dotfiles}"
DOCS="@DOCS@"
CACHE="${XDG_CACHE_HOME:-$HOME/.cache}/mac"
mkdir -p "$CACHE"

say() { printf '%s\n' "$*"; }
warn() { printf 'warning: %s\n' "$*" >&2; }
die() {
  printf 'error: %s\n' "$*" >&2
  exit 2
}

usage() {
  cat <<'EOF'
mac — deterministic macOS management

  mac status [--json]   current generation, lock age, agent versions, disk
  mac diff   [--json]   build the flake and diff it against the running system
  mac apply             build and activate (sudo, Touch ID)
  mac update            nix flake update, then apply
  mac rollback          activate the previous system generation (sudo)
  mac doctor [--json]   ten health checks; 0 clean, 1 findings, 2 error
  mac clean [--agents|--mise|--backups] [--dry-run]
                        clean Homebrew or agent caches; purge pre-Nix mise
                        state; remove Home Manager backups
  mac manual            the checklist only a human can complete
  mac restore           the from-scratch runbook
EOF
}

need_repo() { [ -f "$DOTFILES/flake.nix" ] || die "no flake at $DOTFILES"; }

rebuild() {
  # nix-darwin activation must run as root. Touch ID comes from
  # /etc/pam.d/sudo_local, so the sudo prompt is the approval step.
  if [ -x /run/current-system/sw/bin/darwin-rebuild ]; then
    sudo /run/current-system/sw/bin/darwin-rebuild "$@"
  else
    local nix_bin
    nix_bin=$(command -v nix) || die "no nix on PATH"
    sudo "$nix_bin" run "$DOTFILES#darwin-rebuild" -- "$@"
  fi
}

build_system() {
  nix build --no-link --print-out-paths "$DOTFILES#darwinConfigurations.mac.system"
}

generation() {
  local current link candidate
  current=$(readlink /run/current-system 2>/dev/null) || {
    echo unknown
    return
  }
  for link in /nix/var/nix/profiles/system-*-link; do
    [ -L "$link" ] || continue
    candidate=$(readlink "$link")
    if [ "$candidate" = "$current" ]; then
      candidate=${link##*/system-}
      echo "${candidate%-link}"
      return
    fi
  done
  echo unknown
}

list_generations() {
  local link target generation
  for link in /nix/var/nix/profiles/system-*-link; do
    [ -L "$link" ] || continue
    target=$(readlink "$link")
    generation=${link##*/system-}
    printf '%s\t%s\n' "${generation%-link}" "$target"
  done | sort -n
}

lock_age_days() {
  local stamp
  stamp=$(/usr/bin/stat -f %m "$DOTFILES/flake.lock" 2>/dev/null) || {
    echo null
    return
  }
  echo $((($(date +%s) - stamp) / 86400))
}

agent_version() {
  local bin
  bin=$(command -v "$1" 2>/dev/null) || {
    echo "missing"
    return
  }
  "$bin" --version 2>/dev/null | head -n 1 | sed 's/^[^0-9]*//'
}

free_gib() { df -k / | awk 'NR==2 { print int($4 / 1024 / 1024) }'; }
nix_size() { du -sh /nix/store 2>/dev/null | awk '{ print $1 }'; }

cmd_status() {
  local json=${1:-}
  local gen age dirty disk
  gen=$(generation || echo unknown)
  age=$(lock_age_days)
  dirty=$(git -C "$DOTFILES" status --porcelain 2>/dev/null | wc -l | tr -d ' ')
  disk=$(free_gib)

  if [ "$json" = "--json" ]; then
    jq -n \
      --arg host "$(scutil --get LocalHostName 2>/dev/null || hostname)" \
      --arg generation "$gen" \
      --arg system "$(readlink /run/current-system)" \
      --arg lock_age_days "$age" \
      --arg dirty_files "$dirty" \
      --arg free_gib "$disk" \
      --arg nix_store "$(nix_size)" \
      --arg claude "$(agent_version claude)" \
      --arg codex "$(agent_version codex)" \
      --arg opencode "$(agent_version opencode)" \
      '{
        host: $host,
        generation: $generation,
        system: $system,
        flake_lock_age_days: ($lock_age_days | tonumber?),
        dirty_files: ($dirty_files | tonumber),
        free_gib: ($free_gib | tonumber),
        nix_store: $nix_store,
        agents: { claude: $claude, codex: $codex, opencode: $opencode }
      }'
    return 0
  fi

  say "host        $(scutil --get LocalHostName 2>/dev/null || hostname)"
  say "generation  $gen"
  say "system      $(readlink /run/current-system)"
  say "flake.lock  ${age} day(s) old"
  say "repo        ${dirty} uncommitted file(s)"
  say "disk        ${disk} GiB free, /nix/store $(nix_size)"
  say "agents      claude $(agent_version claude) · codex $(agent_version codex) · opencode $(agent_version opencode)"
}

cmd_diff() {
  local json=${1:-}
  need_repo
  local next
  next=$(build_system)
  if [ "$next" = "$(realpath /run/current-system)" ]; then
    [ "$json" = "--json" ] && jq -n '{ drift: false }'
    [ "$json" = "--json" ] || say "no drift"
    return 0
  fi
  if [ "$json" = "--json" ]; then
    jq -n --arg next "$next" --arg current "$(realpath /run/current-system)" \
      '{ drift: true, next: $next, current: $current }'
    return 1
  fi
  say "drift: $next"
  nix store diff-closures /run/current-system "$next" 2>/dev/null | head -n 80
  return 1
}

cmd_apply() {
  need_repo
  build_system >/dev/null
  rebuild switch --flake "$DOTFILES#mac"
  # Doctor findings (1) are information; an error (2) is still an error.
  local status=0
  mac-doctor || status=$?
  case "$status" in
    0) ;;
    1) warn "mac doctor reported findings" ;;
    *) die "mac doctor failed with exit $status" ;;
  esac
}

cmd_update() {
  need_repo
  (cd "$DOTFILES" && nix flake update)
  cmd_apply
  say "flake.lock updated in the working tree; review and commit it explicitly"
}

cmd_rollback() {
  say "generations:"
  list_generations
  say ""
  rebuild --rollback
}

cmd_doctor() {
  local json=${1:-}
  if [ "$json" = "--json" ]; then
    mac-doctor --json
  else
    mac-doctor
  fi
}

size_kib() { du -sk "$1" 2>/dev/null | awk '{ print $1 }'; }

remove_path() {
  local path=$1 dry=${2:-} note=${3:-}
  if [ "$dry" = "--dry-run" ]; then
    say "would remove $path${note:+ ($note)}"
  else
    say "removing $path${note:+ ($note)}"
    rm -rf "$path"
  fi
}

clean_agents() {
  local dry=${1:-} dir
  for dir in "$HOME/.cache/claude" "$HOME/.cache/codex" "$HOME/.cache/opencode" "$HOME/Library/Caches/claude" "$HOME/Library/Caches/codex" "$HOME/Library/Caches/opencode"; do
    [ -d "$dir" ] || continue
    remove_path "$dir" "$dry"
  done
  if [ "$dry" = "--dry-run" ]; then
    say "dry run: no agent cache removed"
  else
    say "agent caches removed; auth, sessions and project history were left untouched"
  fi
}

clean_mise() {
  local dry=${1:-} data=${MISE_DATA_DIR:-$HOME/.local/share/mise} dir size total=0
  case "$data" in
    / | "$HOME")
      die "refusing to clean mise data at $data"
      ;;
  esac
  [ -d "$data" ] || {
    say "no mise data at $data"
    return
  }
  if [ "${MISE_ACTIVATE_SHIMS:-}" = "true" ] || [ "${MISE_ACTIVATE_SHIMS:-}" = "1" ]; then
    warn "MISE_ACTIVATE_SHIMS is set in this shell; unset it or the next shell re-adds the shims"
  fi
  case ":$PATH:" in
    *"/mise/shims:"*) warn "this shell still has the mise shims dir on PATH; run 'exec zsh' when done" ;;
  esac
  for dir in "$data/installs" "$data/shims"; do
    [ -e "$dir" ] || continue
    size=$(size_kib "$dir")
    total=$((total + ${size:-0}))
    remove_path "$dir" "$dry" "$((size / 1024)) MiB"
  done
  if [ "$dry" = "--dry-run" ]; then
    say "dry run: would free $((total / 1024)) MiB"
  else
    say "freed $((total / 1024)) MiB; mise recreates installs only for projects that declare tools"
  fi
}

clean_backups() {
  local dry=${1:-} file found=0
  # Only the two places Home Manager has ever written a backup: $HOME itself
  # and ~/.config. Walking all of $HOME would crawl ~/Library.
  while IFS= read -r file; do
    [ -n "$file" ] || continue
    found=1
    remove_path "$file" "$dry"
  done < <(
    find "$HOME" -maxdepth 1 -name '*.before-nix-darwin' -type f -print 2>/dev/null
    find "$HOME/.config" -name '*.before-nix-darwin' -type f -print 2>/dev/null
  )
  [ "$found" -eq 1 ] || say "no *.before-nix-darwin files found"
}

cmd_clean() {
  local mode="" dry="" arg
  for arg in "$@"; do
    case "$arg" in
      --dry-run) dry=--dry-run ;;
      --agents | --mise | --backups)
        [ -z "$mode" ] || {
          usage
          die "one clean mode at a time"
        }
        mode=$arg
        ;;
      *)
        usage
        die "unknown clean argument: $arg"
        ;;
    esac
  done
  case "$mode" in
    --agents) clean_agents "$dry" ;;
    --mise) clean_mise "$dry" ;;
    --backups) clean_backups "$dry" ;;
    "")
      if [ "$dry" = "--dry-run" ]; then
        say "dry run: would clean Homebrew caches"
      elif [ -x /opt/homebrew/bin/brew ]; then
        say "cleaning Homebrew caches"
        /opt/homebrew/bin/brew cleanup --prune=30 >/dev/null 2>&1 || warn "brew cleanup failed"
      fi
      say "Nix store garbage collection remains owned by Determinate"
      say "free space now: $(free_gib) GiB"
      ;;
  esac
}

cmd_docs() {
  local file="$DOCS/$1"
  [ -f "$file" ] || die "missing $file"
  cat "$file"
}

cmd_restore() {
  local file="$DOCS/runbook.md" line section=""
  [ -f "$file" ] || die "missing $file"
  if [ ! -t 0 ]; then
    cat "$file"
    return
  fi
  while IFS= read -r line; do
    if [[ "$line" == "## "* ]]; then
      if [ -n "$section" ]; then
        read -r -p "Press Enter for the next restore step..." _
      fi
      section=$line
    fi
    printf '%s\n' "$line"
  done < "$file"
}

case "${1:-}" in
  status) shift; cmd_status "${1:-}" ;;
  diff) shift; cmd_diff "${1:-}" ;;
  apply) cmd_apply ;;
  update) cmd_update ;;
  rollback) cmd_rollback ;;
  doctor) shift; cmd_doctor "${1:-}" ;;
  clean) shift; cmd_clean "$@" ;;
  manual) cmd_docs manual.md ;;
  restore) cmd_restore ;;
  "" | -h | --help | help) usage ;;
  *) usage; die "unknown command: $1" ;;
esac
