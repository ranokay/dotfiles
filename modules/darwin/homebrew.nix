# Homebrew is a cask runner and nothing else: nix-homebrew pins brew itself,
# nix-darwin declares every cask, and no formula is ever installed by hand.
# Brew's bin directory is deliberately absent from PATH so that `brew install`
# cannot shadow a Nix package.
{ ... }:
{
  nix-homebrew = {
    enable = true;
    enableRosetta = false;
    autoMigrate = true;
    user = "ranokay";
  };

  homebrew = {
    enable = true;
    global.autoUpdate = false;
    onActivation = {
      # Migration: leave whatever is already installed alone.
      # Flip to "uninstall" once the curated inventory is complete.
      cleanup = "none";
      autoUpdate = false;
      upgrade = false;
    };

    taps = [ ];
    brews = [ ];
    casks = [ ];
  };
}
