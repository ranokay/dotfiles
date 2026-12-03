# Homebrew is a cask runner and nothing else: nix-homebrew pins brew itself,
# nix-darwin declares every cask, and no formula is ever installed by hand.
# Brew's bin directory is deliberately absent from PATH so that `brew install`
# cannot shadow a Nix package.
{ vars, ... }:
{
  nix-homebrew = {
    enable = true;
    enableRosetta = false;
    autoMigrate = true;
    enableBashIntegration = false;
    enableZshIntegration = false;
    enableFishIntegration = false;
    user = vars.username;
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
    casks = [
      "1password"
      "alienator88-sentinel"
      "bettercmdtab"
      "compresso"
      "font-geist"
      "font-geist-mono"
      "font-jetbrains-mono"
      "font-jetbrains-mono-nerd-font"
      "homebrew-app"
      "iina"
      "keka"
      "localsend"
      "megacmd-app"
      "t3-code"
      "telegram"
      "vlc"
    ];
  };
}
