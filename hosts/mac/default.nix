{ inputs, ... }:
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
    hostName = "mac";
    computerName = "mac";
    localHostName = "mac";
  };

  system.primaryUser = "ranokay";

  # Keeps Touch ID for sudo; /etc/pam.d/sudo_local already enables it.
  security.pam.services.sudo_local.touchIdAuth = true;
  system.stateVersion = 6;

  users.users.ranokay = {
    name = "ranokay";
    home = "/Users/ranokay";
  };

  home-manager = {
    useGlobalPkgs = true;
    useUserPackages = true;
    backupFileExtension = "before-nix-darwin";
    extraSpecialArgs = { inherit inputs; };
    sharedModules = [ inputs.nix-plist-manager.homeManagerModules.default ];
    users.ranokay = import ../../modules/home;
  };
}
