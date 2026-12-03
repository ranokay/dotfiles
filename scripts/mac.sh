#!/usr/bin/env bash
# mac — the only supported way to change this machine's configuration.
#
# Exit codes: 0 clean, 1 drift, 2 error.
set -euo pipefail

# launchd starts this with a bare PATH; the Nix client lives here.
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
  mac apply             build and activate (darwin-rebuild switch)
  mac update            nix flake update, then apply
  mac rollback          activate the previous system generation
  mac doctor [--json]   ten health checks; 0 clean, 1 findings, 2 error
  mac clean [--agents]  clean Homebrew or agent caches; Determinate owns store GC
  mac agents sync       bump only the llm-agents input, smoke test, apply
  mac manual            the checklist only a human can complete
  mac restore           the from-scratch runbook
EOF
}

need_repo() { [ -f "$DOTFILES/flake.nix" ] || die "no flake at $DOTFILES"; }

rebuild() {
  if [ -x /run/current-system/sw/bin/darwin-rebuild ]; then
    /run/current-system/sw/bin/darwin-rebuild "$@"
  else
    nix run "$DOTFILES#darwin-rebuild" -- "$@"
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
  cmd_doctor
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

cmd_clean() {
  local mode=${1:-} dir
  if [ "$mode" = "--agents" ]; then
    for dir in "$HOME/.cache/claude" "$HOME/.cache/codex" "$HOME/.cache/opencode" "$HOME/Library/Caches/claude" "$HOME/Library/Caches/codex" "$HOME/Library/Caches/opencode"; do
      [ -d "$dir" ] && rm -rf "$dir"
    done
    say "agent caches removed; auth, sessions and project history were left untouched"
    return
  fi
  [ -z "$mode" ] || die "usage: mac clean [--agents]"
  if [ -x /opt/homebrew/bin/brew ]; then
    say "cleaning Homebrew caches"
    /opt/homebrew/bin/brew cleanup --prune=30 >/dev/null 2>&1 || warn "brew cleanup failed"
  fi
  say "Nix store garbage collection remains owned by Determinate"
  say "free space now: $(free_gib) GiB"
}

factory_busy() {
  # A Factory Run rewrites targets.json for the issue it is working on.
  # Anything touched in the last two hours counts as in flight.
  [ -d "$HOME/.cache/factory/runs" ] || return 1
  [ -n "$(find "$HOME/.cache/factory/runs" -name targets.json -mmin -120 -print -quit 2>/dev/null)" ]
}

smoke() {
  local bindir=$1 bin
  for bin in claude codex opencode; do
    [ -x "$bindir/$bin" ] || return 1
    "$bindir/$bin" --version >/dev/null 2>&1 || return 1
  done
}

cmd_agents_sync() {
  local auto=${1:-}
  need_repo
  cd "$DOTFILES"

  if pgrep -f 'darwin-rebuild|nix-collect-garbage' >/dev/null 2>&1; then
    say "another rebuild is running, skipping"
    return 0
  fi
  if [ "$auto" = "--auto" ] && factory_busy; then
    say "a Factory Run is in flight, skipping"
    return 0
  fi
  [ -z "$(git status --porcelain)" ] || die "working tree must be clean before syncing agents"

  say "bumping llm-agents"
  nix flake update llm-agents

  say "building"
  local next
  if ! next=$(build_system); then
    git checkout -- flake.lock
    die "build failed, flake.lock restored"
  fi

  local home_path
  if ! home_path=$(nix eval --raw "$DOTFILES#darwinConfigurations.mac.config.home-manager.users.ranokay.home.path"); then
    git checkout -- flake.lock
    die "could not evaluate the Home Manager profile, flake.lock restored"
  fi
  if ! smoke "$home_path/bin"; then
    git checkout -- flake.lock
    die "agent smoke test failed, flake.lock restored"
  fi

  say "activating"
  if ! rebuild switch --flake "$DOTFILES#mac"; then
    git checkout -- flake.lock
    die "activation failed, flake.lock restored"
  fi

  say "agents synced: $(agent_version claude) · $(agent_version codex) · $(agent_version opencode)"
  say "flake.lock updated in the working tree; review and commit it explicitly"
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
  clean) shift; cmd_clean "${1:-}" ;;
  agents)
    shift
    [ "${1:-}" = "sync" ] || die "usage: mac agents sync [--auto]"
    shift
    cmd_agents_sync "${1:-}"
    ;;
  manual) cmd_docs manual.md ;;
  restore) cmd_restore ;;
  "" | -h | --help | help) usage ;;
  *) usage; die "unknown command: $1" ;;
esac
