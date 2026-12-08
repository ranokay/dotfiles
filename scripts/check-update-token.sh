#!/usr/bin/env bash
# Both update workflows open their PR with a token minted for the update
# GitHub App (ADR 0005). A missing client ID or key must fail the run before
# it spends a runner, and the run must never fall back to GITHUB_TOKEN: its
# PR would not start check. The workflow passes only whether the key is set,
# so this script never sees the key itself.
set -euo pipefail

repo=${GITHUB_REPOSITORY:-ranokay/dotfiles}
status=0
if [ -z "${UPDATE_APP_CLIENT_ID:-}" ]; then
  echo "::error::The UPDATE_APP_CLIENT_ID repository variable is unset. Set the update App's client ID with: gh variable set UPDATE_APP_CLIENT_ID -R $repo"
  status=1
fi
if [ "${UPDATE_APP_KEY_SET:-}" != true ]; then
  echo "::error::The UPDATE_APP_PRIVATE_KEY secret is unset. Set the update App's private key with: gh secret set UPDATE_APP_PRIVATE_KEY -R $repo < key.pem"
  status=1
fi
exit "$status"
