#!/usr/bin/env bash
# The gate. `mise run check`, the pre-push hook and CI all run this, so a push
# that passes locally passes in CI. The build budget runs first: an update that
# would compile anything outside the allowlist fails here and names it before
# `nix flake check` builds the closure (ADR 0011).
set -euo pipefail

root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
"$root/scripts/build-budget.sh"
nix flake check "$root"
