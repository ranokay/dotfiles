# mise ships almost daily; nixpkgs lags by weeks, and the Factory requires a
# minimum version. Nix still owns the binary (AGENTS.md rule 1, ADR 0016):
# this fetches the official release asset with a fixed hash and installs it
# unchanged, so nothing compiles.
#
# Bump with: scripts/bump-mise.sh
# It verifies the release's SHASUMS256.txt before rewriting the pin.
{
  fetchurl,
  lib,
  stdenvNoCC,
}:
stdenvNoCC.mkDerivation (finalAttrs: {
  pname = "mise";
  version = "2026.12.3";

  src = fetchurl {
    url = "https://github.com/jdx/mise/releases/download/v${finalAttrs.version}/mise-v${finalAttrs.version}-macos-arm64.tar.gz";
    hash = "sha256-Ez+4j1MOs6Pip2N/WlaMfqW2g8eknzkb45/Lj0s+mMc=";
  };

  sourceRoot = "mise";

  # The archive is a finished binary; unpacking and copying it is the build.
  dontBuild = true;
  dontFixup = true;

  installPhase = ''
    runHook preInstall
    install -Dm755 bin/mise $out/bin/mise
    install -Dm644 man/man1/mise.1 $out/share/man/man1/mise.1
    install -Dm644 share/fish/vendor_conf.d/mise-activate.fish \
      $out/share/fish/vendor_conf.d/mise-activate.fish
    runHook postInstall
  '';

  meta = {
    description = "Polyglot runtime manager (asdf rust clone)";
    homepage = "https://mise.jdx.dev/";
    license = lib.licenses.mit;
    mainProgram = "mise";
    platforms = [ "aarch64-darwin" ];
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
  };
})
