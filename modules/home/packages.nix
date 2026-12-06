# Tools that used to be Homebrew formulae. Rule 2 in AGENTS.md: no formulae
# from Homebrew, so each one has a Nix owner here (nixpkgs, or the pinned
# periphery-cli package). Each tool has exactly one owner (rule 1): Nix, not
# brew and not an installer.
{ inputs, pkgs, ... }:
{
  home.packages = with pkgs; [
    _1password-cli
    bun
    exiftool # image and video metadata, read and written directly
    gitleaks # rule catalog for the Factory secret guard hook
    glab # GitLab CLI
    go
    # git hooks; the pre-commit entries live in modules/home/git.nix, and
    # packages/hk.nix pins the release nixpkgs does not carry yet.
    inputs.self.packages.${pkgs.stdenv.hostPlatform.system}.hk
    jq # mac tasks read the generated expectations with this, not Apple's jq
    just # command runner
    lazygit # terminal git UI, aliased as `lg`
    mpv # video player; no .app bundle, so it is not a cask
    neovim
    nodejs # current LTS, with npx
    # Periphery Pro is proprietary; packages/periphery-cli.nix pins the release.
    inputs.self.packages.${pkgs.stdenv.hostPlatform.system}.periphery-cli
    rclone
    ripgrep # `rg`
    rustup # honours a project's rust-toolchain.toml
    tesseract # OCR; the default set is every tessdata language, as tesseract-lang was
    tree
    uv # manages Python per project
  ];

  programs.mise = {
    enable = true;
    enableZshIntegration = true;
    # nixpkgs lags mise releases by weeks; the flake package is the one owner.
    package = inputs.self.packages.${pkgs.stdenv.hostPlatform.system}.mise;
    globalConfig.settings = {
      auto_update = false;
      # `mise activate` otherwise prepends its shims dir, which shadows Nix
      # ([ADR 0008](../../docs/adr/0008-runtimes-and-path.md)). The hook-env
      # still puts a project's own tools first when you enter it.
      activate_shims = false;
    };
  };

  # Atuin replaces the old `eval "$(atuin init zsh)"` line in ~/.zshrc, which
  # no longer exists; Home Manager writes that init line now.
  programs.atuin = {
    enable = true;
    enableZshIntegration = true;
  };
}
