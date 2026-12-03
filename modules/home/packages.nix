# Command-line tools that used to be Homebrew formulae. Rule 2 in AGENTS.md:
# no formulae from Homebrew, so each one comes from nixpkgs here. Each tool
# has exactly one owner (rule 1): Nix, not brew and not an installer.
{ inputs, pkgs, ... }:
{
  home.packages = with pkgs; [
    _1password-cli
    gitleaks # rule catalog for the Factory secret guard hook
    glab # GitLab CLI
    jadx # Android decompiler
    just # command runner
    lazygit # terminal git UI, aliased as `lg`
    neovim
    rclone
    ripgrep # `rg`
    ruff
    tree
    ty
    uv
  ];

  programs.mise = {
    enable = true;
    enableZshIntegration = true;
    # nixpkgs lags mise releases by weeks; the flake package is the one owner.
    package = inputs.self.packages.${pkgs.stdenv.hostPlatform.system}.mise;
    globalConfig.settings.auto_update = false;
  };

  # Atuin replaces the old `eval "$(atuin init zsh)"` line in ~/.zshrc, which
  # no longer exists; Home Manager writes that init line now.
  programs.atuin = {
    enable = true;
    enableZshIntegration = true;
  };
}
