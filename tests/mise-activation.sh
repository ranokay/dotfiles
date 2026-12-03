#!/usr/bin/env bash
# The gate's ADR 0008 mise invariant, read from the generated files rather than
# the .nix source: activation stays on for per-project tools, and no generated
# startup file puts mise's shims dir on PATH. The inputs are evaluated Home
# Manager results, so the check sees what activation writes.
set -euo pipefail

: "${MISE_ZSH_INTEGRATION:?}"
: "${MISE_ZSH_INIT:?}"
: "${MISE_ZSH_ENV:?}"
: "${MISE_ZSH_ENV_EXTRA:?}"
: "${MISE_SESSION_PATH:?}"
: "${MISE_SESSION_VARIABLES:?}"
: "${MISE_SESSION_VARIABLES_EXTRA:?}"
: "${MISE_GLOBAL_CONFIG:?}"

fail() {
  printf 'FAIL %s\n' "$1" >&2
  exit 1
}

[ "$MISE_ZSH_INTEGRATION" = true ] ||
  fail "programs.mise.enableZshIntegration is false; per-project tools need mise activate's hook-env (ADR 0008)"

remarshal -f toml -t json "$MISE_GLOBAL_CONFIG" |
  jq -e '.settings.activate_shims == false' >/dev/null ||
  fail "settings.activate_shims is not false in the generated ~/.config/mise/config.toml; mise's shims dir would shadow Nix (ADR 0008)"

grep -q 'mise activate zsh' "$MISE_ZSH_INIT" ||
  fail "the generated ~/.zshrc has no mise activate zsh line; programs.mise.enableZshIntegration must stay on for per-project tools (ADR 0008)"

no_shims() { # label file
  if grep -q 'mise/shims' "$2"; then
    fail "$1 puts mise/shims on PATH; the shims dir must stay off PATH (ADR 0008)"
  fi
}

no_shims "the generated .zshrc" "$MISE_ZSH_INIT"
no_shims "the generated .zshenv" "$MISE_ZSH_ENV"
no_shims "programs.zsh.envExtra" "$MISE_ZSH_ENV_EXTRA"
no_shims "home.sessionPath" "$MISE_SESSION_PATH"
no_shims "home.sessionVariables" "$MISE_SESSION_VARIABLES"
no_shims "home.sessionVariablesExtra" "$MISE_SESSION_VARIABLES_EXTRA"

printf 'ok mise activation\n'
