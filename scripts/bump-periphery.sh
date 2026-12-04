#!/usr/bin/env bash
# Bump the pinned Periphery Pro release binary to the newest GitHub release,
# checking the published asset digest before rewriting the pin. ADR 0016.
# Periphery Pro publishes prereleases only: the newest full release wins when
# one exists, otherwise the newest prerelease.
set -euo pipefail

root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
file="$root/packages/periphery-cli.nix"
repo="periphery-pro/cli-releases"
asset_suffix="macos_arm64.zip"

tmp=
restore=
# Any unexpected failure, including the network probe, is an error (2), and a
# half-written pin is rolled back to the previous version and hash.
trap 'if [[ -n "$restore" ]]; then cp "$tmp/periphery-cli.nix" "$file"; fi; exit 2' ERR

old=$(sed -n -E 's/^[[:space:]]*version = "(.*)";$/\1/p' "$file")
if [[ -z "$old" ]]; then
  printf 'bump-periphery: cannot read the pinned version from %s\n' "$file" >&2
  exit 2
fi

# Read the release list. The optional token lifts GitHub's anonymous rate
# limit, which shared runner IPs can exhaust; local runs without one stay
# unauthenticated. It goes in through curl's stdin config so it never appears
# in argv, and xtrace is suspended so `bash -x` cannot print it.
trace=0
case $- in *x*) trace=1 ;; esac
{ set +x; } 2>/dev/null
url="https://api.github.com/repos/$repo/releases?per_page=100"
if [[ -n ${GITHUB_TOKEN:-} ]]; then
  releases=$(printf 'header = "Authorization: Bearer %s"\n' "$GITHUB_TOKEN" |
    curl -fsSL --config - "$url")
else
  releases=$(curl -fsSL "$url")
fi
if ((trace)); then set -x; fi
if [[ $(jq -r 'type' <<<"$releases") != "array" ]]; then
  printf 'bump-periphery: unexpected release payload\n' >&2
  exit 2
fi
if [[ $(jq 'length' <<<"$releases") -ge 100 ]]; then
  printf 'bump-periphery: release page is full; paginate before picking a version\n' >&2
  exit 2
fi
# The API lists releases by creation date, which lags publication when a
# draft waited, so order by published_at before choosing.
version=$(jq -r '
  map(select(.draft | not))
  | sort_by(.published_at) | reverse
  | (map(select(.prerelease | not)) + .)[0].tag_name // empty
' <<<"$releases")
if [[ -z "$version" ]]; then
  printf 'bump-periphery: no published release for %s\n' "$repo" >&2
  exit 2
fi
# The tag is interpolated into the URL and two sed replacements, so reject
# anything that is not a plainly shaped version.
if [[ ! "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+(\.[A-Za-z0-9]+)*$ ]]; then
  printf 'bump-periphery: unexpected release tag: %s\n' "$version" >&2
  exit 2
fi
if [[ "$old" == "$version" ]]; then
  printf 'bump-periphery: already at %s\n' "$version"
  exit 0
fi

tmp=$(mktemp -d)
cp "$file" "$tmp/periphery-cli.nix"
trap 'rm -rf "$tmp"' EXIT
asset="periphery-cli_${version}_${asset_suffix}"
base="https://github.com/$repo/releases/download/$version"
curl -fsSL -o "$tmp/$asset" "$base/$asset"

actual=$(nix hash file --type sha256 --base16 "$tmp/$asset")
published=$(jq -r --arg asset "$asset" --arg tag "$version" '
  .[] | select(.tag_name == $tag) | .assets[]
  | select(.name == $asset) | .digest // empty
' <<<"$releases")
case "$published" in
  sha256:*) published=${published#sha256:} ;;
  "")
    ;;
  *)
    printf 'bump-periphery: unsupported digest for %s: %s\n' "$asset" "$published" >&2
    exit 2
    ;;
esac
if [[ -z "$published" ]]; then
  printf 'bump-periphery: release has no published digest for %s\n' "$asset" >&2
  exit 2
fi
if [[ "$actual" != "$published" ]]; then
  printf 'bump-periphery: checksum mismatch for %s (published: %s, downloaded: %s)\n' \
    "$asset" "${published:-missing}" "$actual" >&2
  exit 2
fi
hash=$(nix hash file --type sha256 --sri "$tmp/$asset")

restore=1
sed -i '' -E "s|^([[:space:]]*version = )\"[^\"]*\";$|\1\"$version\";|" "$file"
sed -i '' -E "s|^([[:space:]]*hash = )\"sha256-[^\"]*\";$|\1\"$hash\";|" "$file"

out=$(nix build --no-link --print-out-paths "$root#periphery-cli")
printf 'bump-periphery: %s -> %s\n' "$old" "$version"
"$out/bin/periphery" version
restore=
