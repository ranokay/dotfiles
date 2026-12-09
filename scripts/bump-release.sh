#!/usr/bin/env bash
# Bump the pinned releases in packages/ (ADR 0016) to their newest GitHub
# release: mise, hk, Periphery Pro and macbar (ADR 0020). Each asset is checked
# against GitHub's published digest before the pin is rewritten, macbar's also
# against its build provenance attestation, and the package is rebuilt and run
# before the new version is reported; any failure restores the old pin.
#
# Usage: scripts/bump-release.sh <mise|hk|periphery|macbar|all>
# Exit 0 when every pin is current or moved, 2 on any error. It reads the
# newest 100 releases by creation date; a full release older than those is
# not a candidate.
set -Eeuo pipefail

root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)

# A half-written pin is rolled back on any exit, and any unexpected failure,
# including a network probe, is an error (2) rather than set -e's 1.
pending="" backup="" work=$(mktemp -d)
trap 'if [[ -n "$pending" ]]; then cp "$backup" "$pending"; fi; rm -rf "$work"' EXIT
trap 'exit 2' ERR

die() {
  printf 'bump-release: %s\n' "$*" >&2
  exit 2
}

# Per artifact: the package file, the release repository, the asset name with
# @V@ for the version, the flake package, the program inside the package and
# the flag that prints its version, for an app the bundle whose signature
# must verify, and for a release we build the workflow that must have signed
# its provenance attestation.
spec() {
  bundle="" signer=""
  case $1 in
    mise)
      file=packages/mise.nix repo=jdx/mise
      asset='mise-v@V@-macos-arm64.tar.gz' attr=mise exe=bin/mise flag=--version
      ;;
    hk)
      file=packages/hk.nix repo=jdx/hk
      asset='hk-aarch64-apple-darwin.tar.gz' attr=hk exe=bin/hk flag=--version
      ;;
    periphery)
      file=packages/periphery-cli.nix repo=periphery-pro/cli-releases
      asset='periphery-cli_@V@_macos_arm64.zip' attr=periphery-cli exe=bin/periphery flag=version
      ;;
    macbar)
      file=packages/macbar.nix repo=ranokay/macbar
      asset='Macbar.app.zip' attr=macbar exe=Applications/Macbar.app/Contents/MacOS/macbar flag=--version
      bundle=Applications/Macbar.app
      signer=ranokay/macbar/.github/workflows/release.yml
      ;;
    *) die "unknown artifact: $1 (expected mise, hk, periphery, macbar or all)" ;;
  esac
}

# The release list, newest first. The optional token lifts GitHub's anonymous
# rate limit, which shared runner IPs can exhaust. It goes in through curl's
# stdin config so it never appears in argv, and xtrace is suspended so
# `bash -x` cannot print it.
releases() {
  local url="https://api.github.com/repos/$1/releases?per_page=100" trace=0
  case $- in *x*) trace=1 ;; esac
  { set +x; } 2>/dev/null
  if [[ -n ${GITHUB_TOKEN:-} ]]; then
    printf 'header = "Authorization: Bearer %s"\n' "$GITHUB_TOKEN" |
      curl -fsSL --config - "$url"
  else
    curl -fsSL "$url"
  fi
  if ((trace)); then set -x; fi
}

bump() {
  local name=$1 file repo asset attr exe flag bundle signer
  spec "$name"
  local path="$root/$file" tmp="$work/$name"
  mkdir -p "$tmp"
  backup="$tmp/pin.nix"
  cp "$path" "$backup"

  local old
  # The first match only, without a pipe into head: under pipefail a SIGPIPE
  # to sed would fail the read. BSD and GNU sed both take this form.
  old=$(sed -n -E '/^[[:space:]]*version = "(.*)";$/{s//\1/p;q;}' "$path")
  [[ -n "$old" ]] || die "$name: cannot read the pinned version from $file"

  local list
  list=$(releases "$repo") || die "$name: cannot list releases of $repo"
  [[ $(jq -r 'type' <<<"$list") == "array" ]] || die "$name: unexpected release payload"

  # The newest full release wins; Periphery Pro publishes prereleases only, so
  # the newest prerelease is the fallback. Order by published_at: the API lists
  # by creation date, which lags publication when a draft waited.
  local pick
  pick=$(jq -c '
    map(select(.draft | not))
    | sort_by(.published_at) | reverse
    | (map(select(.prerelease | not)) + .)[0] // empty
  ' <<<"$list")
  [[ -n "$pick" ]] || die "$name: no published release for $repo"
  if [[ $(jq 'length' <<<"$list") -ge 100 && $(jq -r '.prerelease' <<<"$pick") == "true" ]]; then
    die "$name: release page is full and holds no full release; paginate before picking"
  fi

  local tag version
  tag=$(jq -r '.tag_name' <<<"$pick")
  version=${tag#v}
  # The version is interpolated into a URL and two sed replacements, so reject
  # anything that is not a plainly shaped version.
  [[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+(\.[A-Za-z0-9]+)*$ ]] ||
    die "$name: unexpected release tag: $tag"
  if [[ "$old" == "$version" ]]; then
    printf 'bump-release: %s already at %s\n' "$name" "$version"
    return 0
  fi

  local want=${asset//@V@/$version} url digest
  url=$(jq -r --arg a "$want" 'first(.assets[] | select(.name == $a)) | .browser_download_url' <<<"$pick")
  digest=$(jq -r --arg a "$want" 'first(.assets[] | select(.name == $a)) | .digest // empty' <<<"$pick")
  [[ -n "$url" ]] || die "$name: release $tag has no asset $want"
  case "$digest" in
    sha256:*) digest=${digest#sha256:} ;;
    "") die "$name: release $tag publishes no digest for $want" ;;
    *) die "$name: unsupported digest for $want: $digest" ;;
  esac

  curl -fsSL -o "$tmp/asset" "$url" || die "$name: cannot download $want"
  local actual hash
  actual=$(nix hash file --type sha256 --base16 "$tmp/asset") || die "$name: cannot hash $want"
  [[ "$actual" == "$digest" ]] ||
    die "$name: checksum mismatch for $want (published: $digest, downloaded: $actual)"
  # The digest only proves the download is what the release holds; the
  # attestation proves the release workflow built it on a GitHub-hosted
  # runner, not someone with write access to the release. gh reads the
  # token from GH_TOKEN.
  if [[ -n "$signer" ]]; then
    command -v gh >/dev/null || die "$name: gh is needed to verify $want's attestation"
    gh attestation verify "$tmp/asset" --repo "$repo" --signer-workflow "$signer" \
      --deny-self-hosted-runners >/dev/null ||
      die "$name: $want fails its build provenance attestation (signer $signer)"
  fi
  hash=$(nix hash convert --hash-algo sha256 --from base16 --to sri "$digest") || die "$name: cannot convert the digest"

  # Rewrite through a temp file: `sed -i` differs between BSD and GNU sed.
  pending=$path
  sed -E -e "s|^([[:space:]]*version = )\"[^\"]*\";$|\1\"$version\";|" \
    -e "s|^([[:space:]]*hash = )\"sha256-[^\"]*\";$|\1\"$hash\";|" "$backup" >"$tmp/pin.new" ||
    die "$name: cannot rewrite $file"
  cp "$tmp/pin.new" "$path"

  local out
  out=$(nix build --no-link --print-out-paths "$root#$attr") || die "$name: $attr does not build at $version"
  "$out/$exe" "$flag" >/dev/null || die "$name: the new ${exe##*/} does not run"
  # Apple's codesign, not a Nix one: the same check macOS makes at launch.
  if [[ -n "$bundle" ]]; then
    /usr/bin/codesign --verify --strict "$out/$bundle" || die "$name: the new ${bundle##*/} fails codesign --verify"
  fi
  pending=""
  printf 'bump-release: %s %s -> %s\n' "$name" "$old" "$version"
}

[[ $# -eq 1 ]] || die "usage: scripts/bump-release.sh <mise|hk|periphery|macbar|all>"
if [[ $1 == all ]]; then
  for name in mise hk periphery macbar; do bump "$name"; done
else
  bump "$1"
fi
