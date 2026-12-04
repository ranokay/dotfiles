# Periphery Pro is proprietary and nixpkgs only carries the open-source
# `periphery`, a different product. Nix still owns the binary (AGENTS.md rule 1,
# ADR 0016): this fetches the official release asset with a fixed hash and
# installs it unchanged, so nothing compiles.
#
# Bump with: scripts/bump-periphery.sh
# It verifies the release asset's published digest before rewriting the pin.
{
  fetchurl,
  lib,
  stdenvNoCC,
  unzip,
}:
stdenvNoCC.mkDerivation (finalAttrs: {
  pname = "periphery-cli";
  # Periphery Pro publishes prereleases only; this is the newest one.
  version = "1.0.0.beta.11";

  src = fetchurl {
    url = "https://github.com/periphery-pro/cli-releases/releases/download/${finalAttrs.version}/periphery-cli_${finalAttrs.version}_macos_arm64.zip";
    hash = "sha256-UhY9i8DBPNI6xquHJweplg50utf581JNuSKXoTfNbbo=";
  };

  # The archive is two signed binaries and their documentation; unpacking and
  # copying it is the build. Skip the whole fixup phase: the binaries ship
  # signed with a Developer ID, and any fixup step that rewrites a Mach-O file
  # (strip, install names, rpaths) would invalidate that signature.
  nativeBuildInputs = [ unzip ];
  # The zip holds its files at the top level, with no enclosing directory.
  sourceRoot = ".";
  dontBuild = true;
  dontFixup = true;

  installPhase = ''
    runHook preInstall
    install -Dm755 periphery $out/bin/periphery
    # The binary loads this through @loader_path, so it must sit beside it.
    install -Dm755 libIndexStore.dylib $out/bin/libIndexStore.dylib
    install -Dm644 LICENSE.md $out/share/doc/periphery-cli/LICENSE.md
    install -Dm644 THIRD_PARTY_NOTICES.txt $out/share/doc/periphery-cli/THIRD_PARTY_NOTICES.txt
    runHook postInstall
  '';

  meta = {
    description = "Periphery Pro: Swift unused-code analysis (proprietary)";
    homepage = "https://periphery.pro";
    # All rights reserved; only the bundled third-party parts are MIT.
    license = lib.licenses.unfree;
    mainProgram = "periphery";
    platforms = [ "aarch64-darwin" ];
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
  };
})
