# Tools that used to be Homebrew formulae. Rule 2 in AGENTS.md: no formulae
# from Homebrew, so each one has a Nix owner here (nixpkgs, or the pinned
# periphery-cli package). Each tool has exactly one owner (rule 1): Nix, not
# brew and not an installer.
{ inputs, pkgs, ... }:
{
  home.packages = with pkgs; [
    _1password-cli
    bat # `cat` with paging and syntax highlighting
    bun
    dix # mac diff and mac apply print its closure diff
    eza # `ls` with git status and a tree view
    exiftool # image and video metadata, read and written directly
    fd # `find` that respects .gitignore
    gitleaks # rule catalog for the Factory secret guard hook
    glab # GitLab CLI
    go
    gum # mac's confirm, spinner and generation picker, only at a terminal (ADR 0010)
    hyperfine # command benchmarks, such as shell startup
    # git hooks; the pre-commit entries live in modules/home/git.nix, and
    # packages/hk.nix pins the release nixpkgs does not carry yet.
    inputs.self.packages.${pkgs.stdenv.hostPlatform.system}.hk
    jq # mac tasks read the generated expectations with this, not Apple's jq
    lazygit # terminal git UI, aliased as `lg`
    neovim
    nh # mac clean --generations prunes generations with it (ADR 0015)
    nix-output-monitor # `nom`: build progress for mac diff and mac apply
    nodejs # current LTS, with npx
    # Periphery Pro is proprietary; packages/periphery-cli.nix pins the release.
    inputs.self.packages.${pkgs.stdenv.hostPlatform.system}.periphery-cli
    rclone
    ripgrep # `rg`
    rustup # honours a project's rust-toolchain.toml
    # OCR. All 129 tessdata languages are 1 GiB; these are the ones read
    # here, with the vertical CJK models and orientation detection (osd).
    (tesseract.override {
      enableLanguages = [
        "eng"
        "chi_sim"
        "chi_sim_vert"
        "chi_tra"
        "chi_tra_vert"
        "jpn"
        "jpn_vert"
        "kor"
        "kor_vert"
        "osd"
        "ron"
        "rus"
      ];
    })
    tree
    uv # manages Python per project
  ];

  programs = {
    mise = {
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

    # `, <command>` runs a program from nixpkgs without installing it, and an
    # unknown command names the package that has it. The index is prebuilt
    # (nix-index-database), so nothing indexes nixpkgs here.
    nix-index-database.comma.enable = true;

    # Atuin replaces the old `eval "$(atuin init zsh)"` line in ~/.zshrc, which
    # no longer exists; Home Manager writes that init line now.
    atuin = {
      enable = true;
      enableZshIntegration = true;
    };
  };
}
