{
  inputs,
  lib,
  pkgs,
  vars,
  ...
}:
{
  imports = [
    inputs.determinate.darwinModules.default
    inputs.nix-homebrew.darwinModules.nix-homebrew
    inputs.home-manager.darwinModules.home-manager
    inputs.nix-plist-manager.darwinModules.default
    ../../modules/darwin
  ];

  nixpkgs = {
    hostPlatform = "aarch64-darwin";
    # Only the 1Password CLI and Periphery Pro are unfree; naming them keeps
    # the exception scoped instead of allowing every unfree package.
    config.allowUnfreePredicate =
      pkg:
      builtins.elem (lib.getName pkg) [
        "1password-cli"
        "periphery-cli"
      ];
  };

  # Home Manager's .zshrc runs the one compinit, against a cached dump; the
  # global one in /etc/zshrc ran a second full scan on every shell (#57).
  programs.zsh.enableGlobalCompInit = false;

  networking = {
    hostName = vars.hostname;
    computerName = vars.hostname;
    localHostName = vars.hostname;
  };

  # Package docs are the bulk of a cold activation build and nobody reads
  # them locally; package man pages stay. [ADR 0011](../../docs/adr/0011-build-time.md)
  documentation.enable = false;

  # The uninstaller embeds a fresh nix-darwin system, which rebuilds the whole
  # manual even with `documentation.enable` off. A wipe and restore is the
  # documented removal path, so the embedded build is not worth its closure.
  system = {
    primaryUser = vars.username;
    stateVersion = 6;
    tools.darwin-uninstaller.enable = false;
  };

  # Keeps Touch ID for sudo; /etc/pam.d/sudo_local already enables it.
  security.pam.services.sudo_local.touchIdAuth = true;

  # nix-darwin links these into /Library/Fonts/Nix Fonts and removes them on
  # the next activation when dropped. The family names are the ones the four
  # former font casks provided: Geist, Geist Mono, JetBrains Mono and
  # JetBrainsMono Nerd Font Mono ([ADR 0007](../../docs/adr/0007-homebrew.md)).
  fonts.packages = [
    pkgs.geist-font
    pkgs.jetbrains-mono
    pkgs.nerd-fonts.jetbrains-mono
  ];

  users.users.${vars.username} = {
    name = vars.username;
    description = vars.fullName;
    home = vars.homeDirectory;
  };

  home-manager = {
    useGlobalPkgs = true;
    useUserPackages = true;
    backupFileExtension = "before-nix-darwin";
    extraSpecialArgs = {
      inherit inputs vars;
    };
    sharedModules = [
      inputs.nix-plist-manager.homeManagerModules.default
      inputs.nix-index-database.homeModules.nix-index
    ];
    users.${vars.username} = import ../../modules/home;
  };
}
