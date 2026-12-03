#!/usr/bin/env bash
# Both update workflows open their PR with GH_TOKEN_FOR_UPDATES. A
# GITHUB_TOKEN-authored PR never starts check, so a missing or expired PAT
# must fail the run before it opens an unmergeable PR, and it must never fall
# back to GITHUB_TOKEN (ADR 0005).
set -euo pipefail

repo=${GITHUB_REPOSITORY:-ranokay/dotfiles}
if [ -z "${UPDATE_TOKEN:-}" ]; then
  echo "::error::GH_TOKEN_FOR_UPDATES is unset. A GITHUB_TOKEN-authored PR would not run check; set the fine-grained PAT with: gh secret set GH_TOKEN_FOR_UPDATES -R $repo"
  exit 1
fi
if ! GH_TOKEN="$UPDATE_TOKEN" gh api "repos/$repo" --silent; then
  echo "::error::GH_TOKEN_FOR_UPDATES was rejected (expired or revoked). Rotate the fine-grained PAT and run: gh secret set GH_TOKEN_FOR_UPDATES -R $repo"
  exit 1
fi
