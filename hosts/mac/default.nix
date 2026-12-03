{
  inputs,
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
    config.allowUnfree = true;
  };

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
    sharedModules = [ inputs.nix-plist-manager.homeManagerModules.default ];
    users.${vars.username} = import ../../modules/home;
  };
}
