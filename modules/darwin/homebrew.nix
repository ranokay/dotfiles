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

  # The pinned taps are the catalog, so a declared token that moved out of one
  # fails evaluation instead of failing activation halfway ([ADR 0007](../../docs/adr/0007-homebrew.md)).
  caskLib = import ../../lib/cask-membership.nix { inherit lib; };
  caskTokens = lib.mapAttrs (_: tap: caskLib.tokensAt tap) taps;
  declaredCasks = map caskName config.homebrew.casks;
  missingCasks = caskLib.missing caskTokens declaredCasks;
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
      # `zap` removes undeclared casks and their data, and undeclared App
      # Store apps too. It is on ([ADR 0007](../../docs/adr/0007-homebrew.md)).
      cleanup = if vars.homebrewZap then "zap" else "none";
      autoUpdate = false;
      upgrade = false;
    };

    # Same names as nix-homebrew.taps, the alignment its README documents.
    taps = builtins.attrNames config.nix-homebrew.taps;
    brews = [ ];
    # The [#1](https://github.com/ranokay/dotfiles/issues/1) inventory adopts
    # the apps already on the machine in place: `brew bundle` passes `--adopt`,
    # which keeps the existing bundle (docs/runbook.md has the one-time
    # commands). Ardia, BetterAudio and Droppy stay manual because the cask
    # ships a stable build while the installed app is a nightly or beta, and
    # Glance and Fedora Media Writer because their pinned casks
    # (`glance-chamburr`, `fedora-media-writer`) are disabled by the tap;
    # docs/manual.md lists them with the rest.
    casks = [
      "1password"
      "aldente"
      "alienator88-sentinel"
      "android-studio"
      "bettercmdtab"
      "compresso"
      "cuadriver"
      "easyfind"
      "expo-orbit"
      "helium-browser"
      "homebrew-app"
      "iina"
      "jetbrains-toolbox"
      "keka"
      "localsend"
      "logi-options+"
      "macusb"
      "megacmd-app"
      "mole-app"
      "movist-pro"
      "mp3tag"
      "musicbrainz-picard"
      "obsidian"
      "raycast"
      "recordly"
      "rustdesk"
      "tailscale-app"
      "telegram"
      "transmission"
      "visual-studio-code"
      "vlc"
      "warp"
      "zed"
      "zen"
    ];

    # The eight App Store apps [#1](https://github.com/ranokay/dotfiles/issues/1)
    # keeps, by the ID in each installed bundle's receipt
    # (`mdls -name kMDItemAppStoreAdamID`), so a restore reinstalls them.
    # nix-darwin puts a nixpkgs `mas` on the activation PATH and writes only
    # `mas "Name", id:` Brewfile lines, so this adds no Homebrew formula.
    # Xcode stays manual: it is installed by hand (docs/manual.md).
    masApps = {
      "1Password for Safari" = 1569813296;
      "Blackmagic Disk Speed Test" = 425264550;
      Encrypto = 935235287;
      "MEGA VPN" = 6456784858;
      RocketSim = 1504940162;
      Stempel = 1638437641;
      TestFlight = 899247664;
      Translay = 6756943975;
    };
  };

  # A cask and fonts.packages would install two copies of one family (rule 1).
  # nix-darwin owns fonts; a font cask must not come back.
  assertions = [
    {
      # nix-homebrew sets HOMEBREW_NO_INSTALL_FROM_API only while homebrew-core
      # is a tap. Without it, brew installs casks from the live API instead of
      # the pinned homebrew-cask, so the tap stays even though no formula is
      # installed from it.
      assertion = config.nix-homebrew.taps ? "homebrew/homebrew-core";
      message = "keep homebrew/homebrew-core in nix-homebrew.taps: it is what turns off installs from the live Homebrew API (ADR 0007)";
    }
    {
      assertion = builtins.all (cask: !(lib.hasPrefix "font-" (caskName cask))) config.homebrew.casks;
      message = "fonts come from fonts.packages in hosts/mac, not Homebrew casks (ADR 0007)";
    }
    {
      assertion = missingCasks == [ ];
      message = "casks missing from the pinned taps: ${lib.concatStringsSep ", " missingCasks} (ADR 0007)";
    }
  ];
}
