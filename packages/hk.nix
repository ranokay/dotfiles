# hk 2.15 serves its Pkl schema from the binary (`amends "hk:/Config.pkl"`),
# so hk.pkl no longer names a version; nixpkgs still ships 2.14. Nix owns the
# binary (AGENTS.md rule 1, ADR 0016): this fetches the official release asset
# with a fixed hash and installs it unchanged, so nothing compiles.
#
# Bump with: scripts/bump-release.sh hk
{
  fetchurl,
  installShellFiles,
  lib,
  stdenvNoCC,
}:
stdenvNoCC.mkDerivation (finalAttrs: {
  pname = "hk";
  version = "2.15.0";

  src = fetchurl {
    url = "https://github.com/jdx/hk/releases/download/v${finalAttrs.version}/hk-aarch64-apple-darwin.tar.gz";
    hash = "sha256-EpYV8dbqqdGB4M0095K0mTqjgVI/cYcJbMUddX2IPl4=";
  };

  # The archive holds the binary and a skills/ folder at its top level.
  sourceRoot = ".";

  nativeBuildInputs = [ installShellFiles ];

  # The binary ships signed; any fixup step that rewrites it would break that.
  dontBuild = true;
  dontFixup = true;

  installPhase = ''
    runHook preInstall
    install -Dm755 hk $out/bin/hk
    export HOME=$TMPDIR
    installShellCompletion --cmd hk \
      --bash <($out/bin/hk completion bash) \
      --fish <($out/bin/hk completion fish) \
      --zsh <($out/bin/hk completion zsh)
    runHook postInstall
  '';

  meta = {
    description = "Git hook and project lint manager";
    homepage = "https://hk.jdx.dev/";
    license = lib.licenses.mit;
    mainProgram = "hk";
    platforms = [ "aarch64-darwin" ];
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
  };
})
