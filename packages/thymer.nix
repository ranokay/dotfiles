# Thymer is a proprietary notes app with no Homebrew cask (AGENTS.md rules 1
# and 8, ADR 0016). Nix owns the bundle: this fetches the official
# electron-updater zip with the feed's published sha512 and unpacks it
# unchanged, so nothing compiles. modules/home/packages.nix installs it and
# Home Manager's targets.darwin.copyApps copies it to ~/Applications/Home
# Manager Apps, because Spotlight cannot see links into /nix (ADR 0017).
#
# That copy is writable. Thymer checks its electron-updater feed at launch and
# hourly, and installing an update replaces the writable copy in place; the
# app has no setting or documented flag to disable updates, so the pin still
# wins at each `mac apply`, which restores the copy from this read-only store
# bundle again.
#
# Bump with: scripts/bump-release.sh thymer
{
  fetchurl,
  lib,
  stdenvNoCC,
  unzip,
}:
stdenvNoCC.mkDerivation (finalAttrs: {
  pname = "thymer";
  version = "1.0.20";

  src = fetchurl {
    url = "https://updates.thymer.com/desktop/Thymer-${finalAttrs.version}-arm64-mac.zip";
    hash = "sha512-9qC+I7h5PoCyBnL1DYvUYzsFNBF7sEXSRkWdI9t2lcxcUye0lci+kLLpKyQrsU1xu3GdNk0Z6YvSegklXpDrMQ==";
  };

  nativeBuildInputs = [ unzip ];
  # The zip holds Thymer.app and nothing else.
  sourceRoot = "Thymer.app";
  dontBuild = true;
  # The bundle's Developer ID signature seals every file in it: any fixup step
  # that rewrites a Mach-O file would break it, and so would an AppleDouble file.
  dontFixup = true;

  installPhase = ''
    runHook preInstall
    if [ -n "$(find . -name '._*' -print -quit)" ]; then
      echo "thymer: the zip carries AppleDouble files, which break the bundle's seal" >&2
      exit 1
    fi
    test -x Contents/MacOS/Thymer
    mkdir -p $out/Applications
    cp -R . $out/Applications/Thymer.app
    runHook postInstall
  '';

  meta = {
    description = "Proprietary notes app";
    homepage = "https://thymer.com";
    license = lib.licenses.unfree;
    mainDarwinApp = "Thymer.app";
    platforms = [ "aarch64-darwin" ];
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
  };
})
