# Homebrew is a cask runner and nothing else: nix-homebrew pins brew itself,
# nix-darwin declares every cask, and no formula is ever installed by hand.
# Brew's bin directory is deliberately absent from PATH so that `brew install`
# cannot shadow a Nix package.
{
  config,
  inputs,
  lib,
  vars,
  ...
}:
let
  # Every tap a declared cask lives in. Their revisions are flake inputs, so a
  # cask version moves only in an update PR ([ADR 0007](../../docs/adr/0007-homebrew.md)).
  taps = {
    "homebrew/homebrew-core" = inputs.homebrew-core;
    "homebrew/homebrew-cask" = inputs.homebrew-cask;
    "codeforreal1/homebrew-tap" = inputs.compresso-tap;
  };

  caskName = cask: if builtins.isAttrs cask then cask.name else cask;
in
{
  nix-homebrew = {
    enable = true;
    enableRosetta = false;
    autoMigrate = true;
    enableBashIntegration = false;
    enableZshIntegration = false;
    enableFishIntegration = false;
    user = vars.username;

    inherit taps;
    # Read-only taps: `brew update` and `brew tap` cannot move the catalog
    # away from flake.lock. Activation links the store copies into place, so
    # `mac apply` and `mac update` preflight a mutable Taps directory.
    mutableTaps = false;

    # Homebrew will not load a cask from an untrusted third-party tap. The
    # initial `brew trust` was imperative; declaring it makes a fresh Mac work.
    trust.casks = [ "codeforreal1/tap/compresso" ];
  };

  homebrew = {
    enable = true;
    global.autoUpdate = false;
    onActivation = {
      # `zap` removes undeclared casks and their data. It stays off until
      # [#1](https://github.com/ranokay/dotfiles/issues/1) approves the
      # inventory; flipping vars.homebrewZap is the one-line switch.
      cleanup = if vars.homebrewZap then "zap" else "none";
      autoUpdate = false;
      upgrade = false;
    };

    # Same names as nix-homebrew.taps, the alignment its README documents.
    taps = builtins.attrNames config.nix-homebrew.taps;
    brews = [ ];
    casks = [
      "1password"
      "alienator88-sentinel"
      "bettercmdtab"
      "compresso"
      "homebrew-app"
      "iina"
      "keka"
      "localsend"
      "megacmd-app"
      "t3-code"
      "telegram"
      "vlc"
    ];

    # nix-darwin puts a nixpkgs `mas` on the activation PATH and writes only
    # `mas "Name", id:` Brewfile lines, so this adds no Homebrew formula. The
    # app list waits for [#1](https://github.com/ranokay/dotfiles/issues/1);
    # docs/runbook.md has the App Store sign-in prerequisite.
    masApps = { };
  };

  # A cask and fonts.packages would install two copies of one family (rule 1).
  # nix-darwin owns fonts; a font cask must not come back.
  assertions = [
    {
      assertion = builtins.all (cask: !(lib.hasPrefix "font-" (caskName cask))) config.homebrew.casks;
      message = "fonts come from fonts.packages in hosts/mac, not Homebrew casks (ADR 0007)";
    }
  ];
}
