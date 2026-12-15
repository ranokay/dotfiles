# The one host: its identity, its package set, its user and the Home Manager
# wiring. Everything the system does lives in modules/darwin.
{
  inputs,
  lib,
  options,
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
    # Only the 1Password CLI, Periphery Pro and Thymer are unfree; naming them
    # keeps the exception scoped instead of allowing every unfree package.
    config.allowUnfreePredicate =
      pkg:
      builtins.elem (lib.getName pkg) [
        "1password-cli"
        "periphery-cli"
        "thymer"
      ];
  };

  networking = {
    hostName = vars.hostname;
    computerName = vars.hostname;
    localHostName = vars.hostname;
  };

  system = {
    primaryUser = vars.username;
    stateVersion = 6;
    # `mac status` counts the checkout's commits the running system lacks from
    # this revision, without building anything [#81]. A dirty tree records
    # git's "-dirty" form. Every commit changes the system, so applying a
    # docs-only commit makes a new generation that differs only here.
    configurationRevision = inputs.self.rev or inputs.self.dirtyRev or null;
  };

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
      # The system's option declarations, so `mac inventory` can name the file
      # that declares a system package, cask or job [#83].
      osOptions = options;
    };
    sharedModules = [
      inputs.nix-plist-manager.homeManagerModules.default
      inputs.nix-index-database.homeModules.nix-index
    ];
    users.${vars.username} = import ../../modules/home;
  };
}
