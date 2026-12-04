#!/usr/bin/env bash
# Bump the pinned mise release binary to the latest GitHub release, checking
# the published SHA-256 before rewriting the pin. ADR 0016.
set -euo pipefail

root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
file="$root/packages/mise.nix"
repo="jdx/mise"
asset_suffix="macos-arm64.tar.gz"

tmp=
restore=
# Any unexpected failure, including the network probe, is an error (2), and a
# half-written pin is rolled back to the previous version and hash.
trap 'if [[ -n "$restore" ]]; then cp "$tmp/mise.nix" "$file"; fi; exit 2' ERR

old=$(sed -n -E 's/^[[:space:]]*version = "(.*)";$/\1/p' "$file")
if [[ -z "$old" ]]; then
  printf 'bump-mise: cannot read the pinned version from %s\n' "$file" >&2
  exit 2
fi

latest=$(curl -fsSLI -o /dev/null -w '%{url_effective}' \
  "https://github.com/$repo/releases/latest")
version=${latest##*/}
version=${version#v}
if [[ ! "$version" =~ ^[0-9]{4}\.[0-9]{1,2}\.[0-9]{1,2}$ ]]; then
  printf 'bump-mise: unexpected release tag: %s\n' "$latest" >&2
  exit 2
fi
if [[ "$old" == "$version" ]]; then
  printf 'bump-mise: already at %s\n' "$version"
  exit 0
fi

tmp=$(mktemp -d)
cp "$file" "$tmp/mise.nix"
trap 'rm -rf "$tmp"' EXIT
asset="mise-v${version}-${asset_suffix}"
base="https://github.com/$repo/releases/download/v${version}"
curl -fsSL -o "$tmp/$asset" "$base/$asset"
curl -fsSL -o "$tmp/SHASUMS256.txt" "$base/SHASUMS256.txt"

actual=$(nix hash file --type sha256 --base16 "$tmp/$asset")
expected=$(awk -v a="$asset" '$2 == a || $2 == "./" a { print $1 }' \
  "$tmp/SHASUMS256.txt")
if [[ -z "$expected" || "$actual" != "$expected" ]]; then
  printf 'bump-mise: checksum mismatch for %s (published: %s, downloaded: %s)\n' \
    "$asset" "${expected:-missing}" "$actual" >&2
  exit 2
fi
hash=$(nix hash file --type sha256 --sri "$tmp/$asset")

restore=1
sed -i '' -E "s|^([[:space:]]*version = )\"[^\"]*\";$|\1\"$version\";|" "$file"
sed -i '' -E "s|^([[:space:]]*hash = )\"sha256-[^\"]*\";$|\1\"$hash\";|" "$file"

out=$(nix build --no-link --print-out-paths "$root#mise")
printf 'bump-mise: %s -> %s\n' "$old" "$version"
"$out/bin/mise" --version
restore=
