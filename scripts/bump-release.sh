#!/usr/bin/env bash
# Bump the pinned releases in packages/ (ADR 0016) to their newest release:
# mise, Periphery Pro and macbar from GitHub, Thymer from its electron-updater
# feed. Each asset is checked against the published digest before the pin is
# rewritten; the rebuilt artifact is checked too (macbar's attestation and
# codesign, Thymer's bundle version and signing team), and any failure
# restores the old pin.
#
# Usage: scripts/bump-release.sh <mise|periphery|macbar|thymer|all>
# Exit 0 when every pin is current or moved, 2 on any error. GitHub reads the
# newest 100 releases by creation date; a full release older than those is
# not a candidate.
set -Eeuo pipefail

root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
# Apple's tools, not Nix ones: the same checks macOS makes at launch.
# MAC_PLUTIL and MAC_CODESIGN are the fixture's stubs, honored only with
# MAC_FIXTURE=1 so an exported variable cannot replace a signature check.
PLUTIL=/usr/bin/plutil
CODESIGN=/usr/bin/codesign
if [ "${MAC_FIXTURE:-0}" = 1 ]; then
  PLUTIL=${MAC_PLUTIL:-$PLUTIL}
  CODESIGN=${MAC_CODESIGN:-$CODESIGN}
fi

# A half-written pin is rolled back on any exit, and any unexpected failure,
# including a network probe, is an error (2) rather than set -e's 1.
pending="" backup="" work=$(mktemp -d)
trap 'if [[ -n "$pending" ]]; then cp "$backup" "$pending"; fi; rm -rf "$work"' EXIT
trap 'exit 2' ERR

die() {
  printf 'bump-release: %s\n' "$*" >&2
  exit 2
}

# Per artifact: the source (github or feed), the package file, the release
# repository or feed URL, the asset name with @V@ for the version, the flake
# package, the program inside the package and the flag that prints its
# version, for an app the bundle whose signature must verify, and for a
# release we build the workflow that must have signed its provenance
# attestation. Thymer's feed also supplies the expected bundle version and
# signing team to check after the build.
spec() {
  source=github bundle="" signer="" exe="" flag="" plist="" team="" repo="" feed="" base=""
  case $1 in
    mise)
      file=packages/mise.nix repo=jdx/mise
      asset='mise-v@V@-macos-arm64.tar.gz' attr=mise exe=bin/mise flag=--version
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
    thymer)
      source=feed
      file=packages/thymer.nix attr=thymer
      feed=https://updates.thymer.com/desktop/latest-mac.yml
      base=https://updates.thymer.com/desktop/
      asset='Thymer-@V@-arm64-mac.zip'
      bundle=Applications/Thymer.app
      plist=Applications/Thymer.app/Contents/Info.plist
      team=R55N9K25P6
      ;;
    *) die "unknown artifact: $1 (expected mise, periphery, macbar, thymer or all)" ;;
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

# An electron-updater feed (latest-mac.yml) as rows: `version<TAB>V` once,
# then `file<TAB>URL<TAB>SHA512` per entry of its files list. Every scalar is
# read by value(), so the version, URLs and digests are unquoted alike.
feed_parse() {
  awk '
    function value(line, key) {
      sub("^[[:space:]]*(- )?" key ":[[:space:]]*", "", line)
      sub(/[[:space:]]+$/, "", line)
      gsub(/^"|"$/, "", line)
      return line
    }
    function flush() { if (url != "") print "file\t" url "\t" sha; url = sha = "" }
    /^version:/ && !seen { print "version\t" value($0, "version"); seen = 1; next }
    /^files:[[:space:]]*$/ { in_files = 1; next }
    /^[^[:space:]]/ { if (in_files) flush(); in_files = 0; next }
    !in_files { next }
    /^[[:space:]]*- url:/ { flush(); url = value($0, "url"); next }
    /^[[:space:]]+sha512:/ { sha = value($0, "sha512") }
    END { if (in_files) flush() }
  '
}

bump() {
  local name=$1 file asset attr
  local source bundle signer exe flag plist team repo feed base
  spec "$name"
  [[ -z "$team" || -n "$bundle" ]] || die "$name: the spec names a signing team but no bundle"
  local path="$root/$file" tmp="$work/$name"
  mkdir -p "$tmp"
  backup="$tmp/pin.nix"
  cp "$path" "$backup"

  local old
  # The first match only, without a pipe into head: under pipefail a SIGPIPE
  # to sed would fail the read. BSD and GNU sed both take this form.
  old=$(sed -n -E '/^[[:space:]]*version = "(.*)";$/{s//\1/p;q;}' "$path")
  [[ -n "$old" ]] || die "$name: cannot read the pinned version from $file"

  local version url digest hash actual want
  local list="" pick="" tag="" yml="" files=""
  local version_re='^[0-9]+\.[0-9]+\.[0-9]+(\.[A-Za-z0-9]+)*$'
  if [[ $source == github ]]; then
    list=$(releases "$repo") || die "$name: cannot list releases of $repo"
    [[ $(jq -r 'type' <<<"$list") == "array" ]] || die "$name: unexpected release payload"

    # The newest full release wins; Periphery Pro publishes prereleases only, so
    # the newest prerelease is the fallback. Order by published_at: the API lists
    # by creation date, which lags publication when a draft waited.
    pick=$(jq -c '
      map(select(.draft | not))
      | sort_by(.published_at) | reverse
      | (map(select(.prerelease | not)) + .)[0] // empty
    ' <<<"$list")
    [[ -n "$pick" ]] || die "$name: no published release for $repo"
    if [[ $(jq 'length' <<<"$list") -ge 100 && $(jq -r '.prerelease' <<<"$pick") == "true" ]]; then
      die "$name: release page is full and holds no full release; paginate before picking"
    fi

    tag=$(jq -r '.tag_name' <<<"$pick")
    version=${tag#v}
    # The version is interpolated into a URL and two sed replacements, so reject
    # anything that is not a plainly shaped version.
    [[ "$version" =~ $version_re ]] || die "$name: unexpected release tag: $tag"
  else
    yml=$(curl -fsSL "$feed") || die "$name: cannot read $feed"
    local rows
    rows=$(feed_parse <<<"$yml")
    version=$(awk -F'\t' '$1 == "version" { print $2; exit }' <<<"$rows")
    [[ -n "$version" ]] || die "$name: $feed carries no version"
    [[ "$version" =~ $version_re ]] || die "$name: unexpected feed version: $version"
    files=$(awk -F'\t' '$1 == "file" { print $2 "\t" $3 }' <<<"$rows")
    # An empty list means the feed changed shape, not that the zip is missing.
    [[ -n "$files" ]] || die "$name: $feed lists no files"
  fi
  if [[ "$old" == "$version" ]]; then
    printf 'bump-release: %s already at %s\n' "$name" "$version"
    return 0
  fi

  want=${asset//@V@/$version}
  if [[ $source == github ]]; then
    url=$(jq -r --arg a "$want" 'first(.assets[] | select(.name == $a)) | .browser_download_url' <<<"$pick")
    digest=$(jq -r --arg a "$want" 'first(.assets[] | select(.name == $a)) | .digest // empty' <<<"$pick")
    [[ -n "$url" ]] || die "$name: release $tag has no asset $want"
    case "$digest" in
      sha256:*) digest=${digest#sha256:} ;;
      "") die "$name: release $tag publishes no digest for $want" ;;
      *) die "$name: unsupported digest for $want: $digest" ;;
    esac

    curl -fsSL -o "$tmp/asset" "$url" || die "$name: cannot download $want"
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
  else
    url=$(awk -F'\t' -v want="$want" '$1 == want { print $1; exit }' <<<"$files")
    digest=$(awk -F'\t' -v want="$want" '$1 == want { print $2; exit }' <<<"$files")
    [[ -n "$url" ]] || die "$name: $feed has no file $want"
    [[ -n "$digest" ]] || die "$name: $feed publishes no sha512 for $want"
    [[ "$digest" =~ ^[A-Za-z0-9+/]{86}==$ ]] ||
      die "$name: unsupported sha512 for $want, want electron-updater's base64 digest: $digest"
    curl -fsSL -o "$tmp/asset" "${base%/}/$url" || die "$name: cannot download $url"
    actual=$(nix hash file --type sha512 --base64 "$tmp/asset") || die "$name: cannot hash $url"
    [[ "$actual" == "$digest" ]] ||
      die "$name: checksum mismatch for $url (feed: $digest, downloaded: $actual)"
    # electron-updater publishes the base64 digest, which after its algorithm
    # is already an SRI hash; the GitHub digest is hex, so it is converted.
    hash="sha512-$digest"
  fi

  # Rewrite through a temp file: `sed -i` differs between BSD and GNU sed.
  pending=$path
  sed -E -e "s|^([[:space:]]*version = )\"[^\"]*\";$|\1\"$version\";|" \
    -e "s|^([[:space:]]*hash = )\"[^\"]*\";$|\1\"$hash\";|" "$backup" >"$tmp/pin.new" ||
    die "$name: cannot rewrite $file"
  cp "$tmp/pin.new" "$path"

  local out found signature signed_by
  out=$(nix build --no-link --print-out-paths "$root#$attr") || die "$name: $attr does not build at $version"
  if [[ -n "$exe" ]]; then
    "$out/$exe" "$flag" >/dev/null || die "$name: the new ${exe##*/} does not run"
  fi
  # Apple's codesign, not a Nix one: the same check macOS makes at launch.
  if [[ -n "$bundle" ]]; then
    "$CODESIGN" --verify --strict "$out/$bundle" || die "$name: the new ${bundle##*/} fails codesign --verify"
  fi
  if [[ -n "$plist" ]]; then
    found=$("$PLUTIL" -extract CFBundleShortVersionString raw "$out/$plist" 2>/dev/null) ||
      die "$name: cannot read CFBundleShortVersionString from $plist"
    [[ "$found" == "$version" ]] || die "$name: bundle version $found, want $version"
  fi
  if [[ -n "$team" ]]; then
    signature=$("$CODESIGN" -dv --verbose=2 "$out/$bundle" 2>&1) ||
      die "$name: cannot read the signature of ${bundle##*/}"
    signed_by=$(awk -F= '$1 == "TeamIdentifier" { print $2; exit }' <<<"$signature")
    [[ "$signed_by" == "$team" ]] ||
      die "$name: ${bundle##*/} is signed by team ${signed_by:-unknown}, want $team (codesign: ${signature//$'\n'/; })"
  fi
  pending=""
  printf 'bump-release: %s %s -> %s\n' "$name" "$old" "$version"
}

[[ $# -eq 1 ]] || die "usage: scripts/bump-release.sh <mise|periphery|macbar|thymer|all>"
if [[ $1 == all ]]; then
  for name in mise periphery macbar thymer; do bump "$name"; done
else
  bump "$1"
fi
