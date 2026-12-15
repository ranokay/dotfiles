#!/usr/bin/env bash
# Fixture for scripts/bump-release.sh's non-GitHub source: Thymer's
# electron-updater feed. No network and no real build: curl, nix, plutil and
# codesign are stubs. Covers the feed parse, checksum check, pin rewrite,
# bundle version and signing-team checks, rollback on failure, the all loop
# and the usage text.
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

fail() {
  printf 'FAIL %s: %s\n' "$1" "$2" >&2
  exit 1
}

repo=$work/repo
mkdir -p "$repo/scripts" "$repo/packages" "$work/bin"
cp "$here/../scripts/bump-release.sh" "$repo/scripts/bump-release.sh"

# The pin under test is the real packages/thymer.nix moved back to an older
# version, so the rewrite is proven on its layout: a bump to the feed's
# version must give back the real file byte for byte.
real_pin=$here/../packages/thymer.nix
new_version=$(sed -n -E 's/^[[:space:]]*version = "(.*)";$/\1/p' "$real_pin")
new_sha=$(sed -n -E 's/^[[:space:]]*hash = "sha512-(.*)";$/\1/p' "$real_pin")
[ -n "$new_version" ] && [ -n "$new_sha" ] || fail "fixture" "cannot read the real Thymer pin"
old_version=0.0.1

cat >"$work/bin/curl" <<'EOF'
#!/usr/bin/env bash
printf 'curl %s\n' "$*" >>"$STUB_LOG"
out=""
url=""
prev=""
for arg in "$@"; do
  if [ "$prev" = "-o" ]; then out=$arg; fi
  case $arg in http*) url=$arg ;; esac
  prev=$arg
done
case $url in
  https://updates.thymer.com/desktop/latest-mac.yml)
    [ -z "${STUB_FEED_FAIL:-}" ] || exit 1
    cat "$STUB_FEED"
    ;;
  https://updates.thymer.com/desktop/*)
    [ -z "${STUB_ASSET_FAIL:-}" ] || exit 1
    cat "$STUB_ASSET" >"$out"
    ;;
  https://api.github.com/repos/jdx/mise/releases*)
    if [ -n "${STUB_MISE_RELEASES:-}" ]; then cat "$STUB_MISE_RELEASES"; else
      printf '[{"draft":false,"prerelease":false,"published_at":"2026-01-01T00:00:00Z","tag_name":"v2026.1.1"}]\n'
    fi
    ;;
  https://github.com/jdx/mise/releases/download/*)
    cat "$STUB_ASSET" >"$out"
    ;;
  https://api.github.com/repos/periphery-pro/cli-releases/releases*)
    printf '[{"draft":false,"prerelease":false,"published_at":"2026-01-01T00:00:00Z","tag_name":"v0.0.1"}]\n'
    ;;
  https://api.github.com/repos/ranokay/macbar/releases*)
    printf '[{"draft":false,"prerelease":false,"published_at":"2026-01-01T00:00:00Z","tag_name":"v0.0.1"}]\n'
    ;;
  *)
    printf 'curl stub: unexpected url %s\n' "$url" >&2
    exit 2
    ;;
esac
EOF
cat >"$work/bin/nix" <<'EOF'
#!/usr/bin/env bash
printf 'nix %s\n' "$*" >>"$STUB_LOG"
case "$1 ${2:-}" in
  "hash file")
    case "$*" in
      *--type\ sha512*) printf '%s\n' "${STUB_SHA512:?}" ;;
      *--type\ sha256*) printf '%s\n' "${STUB_SHA256:-}" ;;
      *) exit 2 ;;
    esac
    ;;
  "hash convert")
    printf '%s\n' "${STUB_SRI:?}"
    ;;
  "build --no-link")
    printf '%s\n' "${STUB_OUT:?}"
    ;;
  *)
    printf 'nix stub: unexpected call: %s\n' "$*" >&2
    exit 2
    ;;
esac
EOF
cat >"$work/bin/plutil" <<'EOF'
#!/usr/bin/env bash
printf 'plutil %s\n' "$*" >>"$STUB_LOG"
[ "${1:-} ${2:-} ${3:-}" = "-extract CFBundleShortVersionString raw" ] || exit 2
case ${4:-} in */Applications/Thymer.app/Contents/Info.plist) ;; *) exit 2 ;; esac
cat "$4"
EOF
cat >"$work/bin/codesign" <<'EOF'
#!/usr/bin/env bash
printf 'codesign %s\n' "$*" >>"$STUB_LOG"
case ${!#} in */Applications/Thymer.app) ;; *) exit 2 ;; esac
case ${1:-} in
  --verify)
    [ "${2:-}" = "--strict" ] || exit 2
    [ -z "${STUB_VERIFY_FAIL:-}" ] || exit 1
    ;;
  -dv)
    printf 'Authority=Developer ID Application: Stunf B.V. (R55N9K25P6)\n' >&2
    printf 'TeamIdentifier=%s\n' "${STUB_TEAM:-}" >&2
    ;;
  *)
    printf 'codesign stub: unexpected call: %s\n' "$*" >&2
    exit 2
    ;;
esac
EOF
chmod +x "$work/bin/curl" "$work/bin/nix" "$work/bin/plutil" "$work/bin/codesign"

write_package() { # file version hash
  cat >"$repo/packages/$1" <<EOF
{
  pname = "${1%.nix}";
  version = "$2";

  src = fetchurl {
    url = "https://example.invalid/$1";
    hash = "$3";
  };

  meta = {
    description = "fixture";
  };
}
EOF
}

mkdir -p "$work/orig"
write_package mise.nix 2026.1.1 'sha256-old='
write_package periphery-cli.nix 0.0.1 'sha256-old='
write_package macbar.nix 0.0.1 'sha256-old='
thymer_pin() { # version hash
  sed -E -e "s|^([[:space:]]*version = )\"[^\"]*\";$|\\1\"$1\";|" \
    -e "s|^([[:space:]]*hash = )\"[^\"]*\";$|\\1\"$2\";|" "$real_pin" >"$repo/packages/thymer.nix"
}
thymer_pin "$old_version" 'sha512-old='
cp "$repo/packages/"*.nix "$work/orig/"

reset() {
  cp "$work/orig/"*.nix "$repo/packages/"
  rm -f "$work/log" "$work/out.txt" "$work/err.txt"
  mkdir -p "$work/out/Applications/Thymer.app/Contents"
  printf '%s\n' "$new_version" >"$work/out/Applications/Thymer.app/Contents/Info.plist"
  cat >"$work/feed.yml" <<EOF
version: $new_version
files:
  - url: Thymer-$new_version-arm64-mac.zip
    sha512: $new_sha
    size: 120020158
  - url: Thymer-$new_version-arm64.dmg
    sha512: fW7dn6A2hn9e29iKyc0oGdkaXeJ7TXWP/cohfN9wnDrmu+oZfq5gxOCHH/L7FF0k8/i3Jrj9/zDivguVl9U0AQ==
    size: 124552667
path: Thymer-$new_version-arm64-mac.zip
sha512: $new_sha
releaseDate: '2026-09-23T13:45:14.078Z'
EOF
  printf 'zip fixture\n' >"$work/asset"
  STUB_FEED="$work/feed.yml"
  STUB_ASSET="$work/asset"
  STUB_SHA512="$new_sha"
  STUB_TEAM=R55N9K25P6
  STUB_OUT="$work/out"
  STUB_LOG="$work/log"
  unset STUB_FEED_FAIL STUB_ASSET_FAIL STUB_VERIFY_FAIL STUB_SHA256 STUB_SRI STUB_MISE_RELEASES FIXTURE || true
}

run_bump() {
  local status=0
  env PATH="$work/bin:$PATH" GITHUB_TOKEN= GH_TOKEN= \
    STUB_FEED="$STUB_FEED" STUB_ASSET="$STUB_ASSET" STUB_SHA512="$STUB_SHA512" \
    STUB_OUT="$STUB_OUT" STUB_TEAM="$STUB_TEAM" STUB_LOG="$STUB_LOG" \
    STUB_FEED_FAIL="${STUB_FEED_FAIL:-}" STUB_ASSET_FAIL="${STUB_ASSET_FAIL:-}" \
    STUB_VERIFY_FAIL="${STUB_VERIFY_FAIL:-}" STUB_SHA256="${STUB_SHA256:-}" \
    STUB_SRI="${STUB_SRI:-}" STUB_MISE_RELEASES="${STUB_MISE_RELEASES:-}" \
    MAC_FIXTURE="${FIXTURE-1}" MAC_PLUTIL="$work/bin/plutil" MAC_CODESIGN="$work/bin/codesign" \
    bash "$repo/scripts/bump-release.sh" "$@" >"$work/out.txt" 2>"$work/err.txt" || status=$?
  return "$status"
}

backup() { cp "$repo/packages/thymer.nix" "$work/before.nix"; }
assert_restored() { # label
  cmp -s "$work/before.nix" "$repo/packages/thymer.nix" ||
    fail "$1" "the pin was not restored on failure"
}
expect_fail() { # label error-pattern
  local label=$1 pattern=$2 status=0
  run_bump thymer || status=$?
  [ "$status" -eq 2 ] || fail "$label" "exit $status, want 2"
  grep -q "$pattern" "$work/err.txt" ||
    fail "$label" "unexpected error: $(cat "$work/err.txt")"
  assert_restored "$label"
}

# The happy path: feed version and zip's sha512 replace the pin after the
# download matches, and the bundle's version and team are checked.
reset
backup
status=0
run_bump thymer || status=$?
[ "$status" -eq 0 ] || fail "thymer bump" "exit $status: $(cat "$work/err.txt")"
grep -qx "bump-release: thymer $old_version -> $new_version" "$work/out.txt" ||
  fail "thymer bump" "unexpected output: $(cat "$work/out.txt")"
grep -qx "  version = \"$new_version\";" "$repo/packages/thymer.nix" ||
  fail "thymer bump" "version was not rewritten"
grep -qx "    hash = \"sha512-$new_sha\";" "$repo/packages/thymer.nix" ||
  fail "thymer bump" "sha512 hash was not rewritten"
grep -Eq "curl -fsSL -o [^ ]*/thymer/asset https://updates.thymer.com/desktop/Thymer-$new_version-arm64-mac.zip" "$work/log" ||
  fail "thymer bump" "the zip was not downloaded from the feed's base URL: $(cat "$work/log")"
grep -Eq "nix hash file --type sha512 --base64 [^ ]*/thymer/asset" "$work/log" ||
  fail "thymer bump" "the zip was not hashed with sha512"
grep -q "nix build --no-link --print-out-paths $repo#thymer" "$work/log" ||
  fail "thymer bump" "the package was not built"
grep -q "plutil -extract CFBundleShortVersionString raw $work/out/Applications/Thymer.app/Contents/Info.plist" "$work/log" ||
  fail "thymer bump" "the bundle version was not checked"
grep -q "codesign --verify --strict $work/out/Applications/Thymer.app" "$work/log" ||
  fail "thymer bump" "codesign --verify was not run"
grep -q "codesign -dv --verbose=2 $work/out/Applications/Thymer.app" "$work/log" ||
  fail "thymer bump" "the signing team was not checked"
cmp -s "$real_pin" "$repo/packages/thymer.nix" ||
  fail "thymer bump" "the rewritten pin differs from packages/thymer.nix: $(diff "$real_pin" "$repo/packages/thymer.nix")"
printf 'ok thymer bump\n'

# A pin already at the feed's version does nothing and builds nothing.
reset
thymer_pin "$new_version" "sha512-old="
backup
status=0
run_bump thymer || status=$?
[ "$status" -eq 0 ] || fail "thymer current" "exit $status: $(cat "$work/err.txt")"
grep -qx "bump-release: thymer already at $new_version" "$work/out.txt" ||
  fail "thymer current" "unexpected output: $(cat "$work/out.txt")"
! grep -q "Thymer-$new_version-arm64-mac.zip" "$work/log" ||
  fail "thymer current" "downloaded the asset although the pin was current"
! grep -q "nix build" "$work/log" || fail "thymer current" "built although the pin was current"
cmp -s "$work/before.nix" "$repo/packages/thymer.nix" ||
  fail "thymer current" "rewrote the pin"
printf 'ok thymer already current\n'

# all runs the GitHub targets too, and includes thymer.
reset
status=0
run_bump all || status=$?
[ "$status" -eq 0 ] || fail "all" "exit $status: $(cat "$work/err.txt")"
[ "$(cat "$work/out.txt")" = "$(printf 'bump-release: mise already at 2026.1.1\nbump-release: periphery already at 0.0.1\nbump-release: macbar already at 0.0.1\nbump-release: thymer %s -> %s' "$old_version" "$new_version")" ] ||
  fail "all" "unexpected output: $(cat "$work/out.txt")"
grep -qx "  version = \"$new_version\";" "$repo/packages/thymer.nix" ||
  fail "all" "did not update thymer"
printf 'ok all includes thymer\n'

# A downloaded zip that does not match the feed sha512 restores the pin.
reset
backup
STUB_SHA512='different-hash=='
expect_fail "checksum mismatch" "checksum mismatch for Thymer-$new_version-arm64-mac.zip"
! grep -q "nix build" "$work/log" || fail "checksum mismatch" "built after the checksum failed"
printf 'ok checksum mismatch restores the pin\n'

# A feed without the zip, or a malformed version/hash, restores the pin.
reset
backup
sed "s/Thymer-$new_version-arm64-mac.zip/other.zip/g" "$work/feed.yml" >"$work/feed-nozip.yml"
STUB_FEED="$work/feed-nozip.yml"
expect_fail "feed without zip" "has no file Thymer-$new_version-arm64-mac.zip"
printf 'ok feed without zip fails\n'

reset
backup
grep -v -e '^  - url:' -e '^    sha512:' -e '^    size:' "$work/feed.yml" >"$work/feed-nofiles.yml"
STUB_FEED="$work/feed-nofiles.yml"
expect_fail "feed without files" "lists no files"
printf 'ok feed without files fails\n'

# A feed entry pointing at another host is never picked: only the exact zip
# name is, so the download cannot leave the feed's base URL.
reset
backup
sed "s|url: Thymer-$new_version-arm64-mac.zip|url: https://elsewhere.invalid/Thymer-$new_version-arm64-mac.zip|" \
  "$work/feed.yml" >"$work/feed-offhost.yml"
STUB_FEED="$work/feed-offhost.yml"
expect_fail "off-host url" "has no file Thymer-$new_version-arm64-mac.zip"
! grep -q "elsewhere.invalid" "$work/log" || fail "off-host url" "downloaded from another host"
printf 'ok off-host feed url is never downloaded\n'

# Without MAC_FIXTURE=1 the plutil and codesign overrides are ignored, so an
# exported variable cannot replace a signature check.
reset
backup
FIXTURE=
expect_fail "fixture guard" "fails codesign --verify"
! grep -Eq "^(plutil|codesign) " "$work/log" || fail "fixture guard" "used the stubs without MAC_FIXTURE=1"
printf 'ok overrides need MAC_FIXTURE=1\n'

# A GitHub pin moves too: the asset's sha256 digest is checked, converted to
# SRI, written and the new program run.
reset
cat >"$work/mise-releases.json" <<EOF
[{"draft":false,"prerelease":false,"published_at":"2026-02-01T00:00:00Z","tag_name":"v2026.2.1",
  "assets":[{"name":"mise-v2026.2.1-macos-arm64.tar.gz",
    "browser_download_url":"https://github.com/jdx/mise/releases/download/v2026.2.1/mise-v2026.2.1-macos-arm64.tar.gz",
    "digest":"sha256:$(printf 'a%.0s' {1..64})"}]}]
EOF
STUB_MISE_RELEASES="$work/mise-releases.json"
STUB_SHA256=$(printf 'a%.0s' {1..64})
STUB_SRI='sha256-new='
mkdir -p "$work/out/bin"
cat >"$work/out/bin/mise" <<'STUB'
#!/usr/bin/env bash
printf 'mise %s\n' "$*" >>"$STUB_LOG"
echo 2026.2.1
STUB
chmod +x "$work/out/bin/mise"
status=0
run_bump mise || status=$?
[ "$status" -eq 0 ] || fail "mise bump" "exit $status: $(cat "$work/err.txt")"
grep -qx "bump-release: mise 2026.1.1 -> 2026.2.1" "$work/out.txt" ||
  fail "mise bump" "unexpected output: $(cat "$work/out.txt")"
grep -qx '  version = "2026.2.1";' "$repo/packages/mise.nix" || fail "mise bump" "version was not rewritten"
grep -qx '    hash = "sha256-new=";' "$repo/packages/mise.nix" || fail "mise bump" "hash was not rewritten"
grep -q "nix hash convert --hash-algo sha256 --from base16 --to sri" "$work/log" ||
  fail "mise bump" "the digest was not converted to SRI"
grep -qx "mise --version" "$work/log" || fail "mise bump" "the new mise was not run"
printf 'ok a GitHub pin moves\n'

reset
backup
sed "s/^version: .*/version: 1.0.20;bad/" "$work/feed.yml" >"$work/feed-badversion.yml"
STUB_FEED="$work/feed-badversion.yml"
expect_fail "bad feed version" "unexpected feed version"
printf 'ok bad feed version fails\n'

reset
backup
sed "s/    sha512: $new_sha/    sha512: short/" "$work/feed.yml" >"$work/feed-badhash.yml"
STUB_FEED="$work/feed-badhash.yml"
expect_fail "bad feed hash" "unsupported sha512"
printf 'ok bad feed hash fails\n'

reset
backup
STUB_FEED_FAIL=1
expect_fail "feed unreachable" "cannot read https://updates.thymer.com/desktop/latest-mac.yml"
printf 'ok feed unreachable fails\n'

# The unpacked bundle must report the feed's version and be signed by the
# expected Developer ID team.
reset
backup
printf '%s\n' "$old_version" >"$work/out/Applications/Thymer.app/Contents/Info.plist"
expect_fail "bundle version" "bundle version $old_version, want $new_version"
printf 'ok wrong bundle version restores the pin\n'

reset
backup
STUB_TEAM=AAAAAAAAAA
expect_fail "signing team" "signed by team AAAAAAAAAA, want R55N9K25P6"
printf 'ok wrong signing team restores the pin\n'

reset
backup
STUB_VERIFY_FAIL=1
expect_fail "codesign verify" "fails codesign --verify"
printf 'ok failed codesign verify restores the pin\n'

# Usage and unknown targets name the new source.
reset
status=0
run_bump || status=$?
[ "$status" -eq 2 ] || fail "usage" "exit $status, want 2"
grep -q "usage: scripts/bump-release.sh <mise|periphery|macbar|thymer|all>" "$work/err.txt" ||
  fail "usage" "unexpected error: $(cat "$work/err.txt")"
status=0
run_bump bogus || status=$?
[ "$status" -eq 2 ] || fail "unknown target" "exit $status, want 2"
grep -q "unknown artifact: bogus (expected mise, periphery, macbar, thymer or all)" "$work/err.txt" ||
  fail "unknown target" "unexpected error: $(cat "$work/err.txt")"
status=0
run_bump thymer extra || status=$?
[ "$status" -eq 2 ] || fail "extra argument" "exit $status, want 2"
grep -q "usage: scripts/bump-release.sh" "$work/err.txt" ||
  fail "extra argument" "unexpected error: $(cat "$work/err.txt")"
[ ! -e "$work/log" ] || ! grep -q "^curl" "$work/log" || fail "extra argument" "reached the network"
printf 'ok usage names thymer\n'

printf 'ok bump-release\n'
