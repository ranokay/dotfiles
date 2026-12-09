# macbar is this Mac's menu bar app ([ADR 0020](../docs/adr/0020-macbar.md)),
# built and signed ad hoc by its own release CI. Nix owns the bundle
# (AGENTS.md rule 1, ADR 0016): this fetches the release zip with a fixed
# hash, which is GitHub's digest of the asset, and unpacks it unchanged, so
# nothing compiles. modules/home/macbar.nix runs it from the store.
#
# Bump with: scripts/bump-release.sh macbar
{
  fetchurl,
  lib,
  stdenvNoCC,
  unzip,
}:
stdenvNoCC.mkDerivation (finalAttrs: {
  pname = "macbar";
  version = "0.2.0";

  src = fetchurl {
    url = "https://github.com/ranokay/macbar/releases/download/v${finalAttrs.version}/Macbar.app.zip";
    hash = "sha256-TbqwGk/YHngPArL6rV1msWQzcJz0ul3ht28F5V4T7ZA=";
  };

  nativeBuildInputs = [ unzip ];
  # The zip holds Macbar.app and nothing else.
  sourceRoot = "Macbar.app";
  dontBuild = true;
  # The bundle's ad-hoc signature seals every file in it: any fixup step that
  # rewrites a Mach-O file would break it, and so would an AppleDouble file.
  dontFixup = true;

  installPhase = ''
    runHook preInstall
    if [ -n "$(find . -name '._*' -print -quit)" ]; then
      echo "macbar: the zip carries AppleDouble files, which break the bundle's seal" >&2
      exit 1
    fi
    # The agent and the bump script run this path.
    test -x Contents/MacOS/macbar
    mkdir -p $out/Applications
    cp -R . $out/Applications/Macbar.app
    runHook postInstall
  '';

  meta = {
    description = "Menu bar status and map of this Mac's configuration";
    homepage = "https://github.com/ranokay/macbar";
    # No mainProgram: the executable lives inside the bundle, not in bin/,
    # so lib.getExe and `nix run` would name a missing file.
    platforms = [ "aarch64-darwin" ];
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
  };
})
