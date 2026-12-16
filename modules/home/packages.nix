# Command-line tools. Homebrew runs casks only (AGENTS.md rule 2), so each
# tool has a Nix owner here: nixpkgs, or a pinned release in packages/. Each
# tool has exactly one owner (rule 1): Nix, not brew and not an installer.
{ inputs, pkgs, ... }:
{
  home.packages = with pkgs; [
    _1password-cli
    bat # `cat` with paging and syntax highlighting
    bun
    # VS Code's `code`. The cask links it into Homebrew's bin, which is not on
    # PATH (rule 2), so this launcher is its one owner there (WA-012). Shells
    # use it; macbar opens a file through /usr/bin/open instead (ADR 0022).
    (writeShellApplication {
      name = "code";
      meta.description = "VS Code's command-line launcher, run from the cask's app";
      text = ''
        exec "/Applications/Visual Studio Code.app/Contents/Resources/app/bin/code" "$@"
      '';
    })
    dix # mac diff and mac apply print its closure diff
    eza # `ls` with git status and a tree view
    exiftool # image and video metadata, read and written directly
    fd # `find` that respects .gitignore
    gitleaks # rule catalog for the Factory secret guard hook
    glab # GitLab CLI
    go
    gum # mac's confirm, spinner and generation picker, only at a terminal (ADR 0010)
    hyperfine # command benchmarks, such as shell startup
    # git hooks; the pre-commit entries live in modules/home/git.nix.
    hk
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
    # Thymer is a GUI app with no cask; packages/thymer.nix pins the release.
    # Home Manager's copyApps, on by default since stateVersion 25.11, copies it
    # to ~/Applications/Home Manager Apps, where Spotlight finds it. That copy
    # is writable and Thymer self-updates; the next mac apply restores the pin.
    inputs.self.packages.${pkgs.stdenv.hostPlatform.system}.thymer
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
      # nixpkgs lags mise releases by weeks; the flake package is the one
      # owner (WA-011).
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

    # Home Manager writes Atuin's zsh init line, its config and the daemon's
    # launchd agent. Atuin's own autostart would write a plist that freezes
    # the PATH of whichever shell started it, so it stays off.
    atuin = {
      enable = true;
      enableZshIntegration = true;
      daemon.enable = true;
      settings = {
        # Enter runs the selected command instead of only editing it.
        enter_accept = true;
        # Fuzzy search through the daemon's in-memory index.
        search_mode = "daemon-fuzzy";
        sync.records = true;
        daemon.autostart = false;
        ai.enabled = true;
      };
    };
  };
}
