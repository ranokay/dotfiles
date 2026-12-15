# One canary per docs/workarounds.md entry whose reason a machine can see,
# keyed by its ID: `holds` is true while the upstream behaviour that needs the
# workaround is still there. The `workaround-canaries` check fails when an
# input update removes a reason, so the update that makes a workaround
# unnecessary is the one that names it. An entry checked by its own flake
# check, or by hand, has no canary here (see its **Check:** line).
{
  lib,
  pkgs,
  self,
  mac,
}:
let
  inherit (self) inputs;
  lines = file: lib.splitString "\n" (builtins.readFile file);
  matches = pattern: line: builtins.match pattern line != null;
  # Whether a line matching `want` follows, within `within` lines, a line
  # matching `marker`.
  near =
    file: marker: want: within:
    let
      all = lines file;
      count = builtins.length all;
      at = lib.findFirst (i: matches marker (builtins.elemAt all i)) null (lib.range 0 (count - 1));
    in
    at != null
    && lib.any (i: i < count && matches want (builtins.elemAt all i)) (lib.range at (at + within));
  hmOptions = mac.options.home-manager.users.type.nestedTypes.elemType.getSubOptions [ ];
in
{
  WA-001 = {
    holds =
      near "${inputs.nix-homebrew}/modules/default.nix" ''.*prefix\.taps \? "homebrew/homebrew-core".*''
        ".*export HOMEBREW_NO_INSTALL_FROM_API=1.*"
        3;
    reason = "nix-homebrew turns API installs off only when homebrew/homebrew-core is a tap";
  };

  WA-002 =
    let
      uninstaller = lines "${inputs.nix-darwin}/pkgs/darwin-uninstaller/default.nix";
    in
    {
      holds =
        lib.any (matches ".*eval-config\\.nix.*") uninstaller
        && !lib.any (matches ".*documentation\\.enable.*") uninstaller;
      reason = "nix-darwin's uninstaller embeds a system that builds the manual";
    };

  WA-003 = {
    holds =
      hmOptions.programs.ssh ? enableDefaultConfig && hmOptions.programs.ssh.enableDefaultConfig.default;
    reason = "Home Manager's programs.ssh.enableDefaultConfig exists and defaults to true";
  };

  # A new nix-homebrew option is read before this list grows: it may be the
  # taps environment or the setup script.
  WA-004 = {
    holds =
      builtins.attrNames mac.options.nix-homebrew == [
        "autoMigrate"
        "defaultArm64Prefix"
        "defaultIntelPrefix"
        "enable"
        "enableBashIntegration"
        "enableFishIntegration"
        "enableRosetta"
        "enableZshIntegration"
        "extraEnv"
        "group"
        "mutableTaps"
        "package"
        "patchBrew"
        "prefixes"
        "taps"
        "trust"
        "user"
      ];
    reason = "nix-homebrew has no option for its taps environment (its option list is unchanged)";
  };

  WA-005 = {
    holds = lib.versionOlder pkgs.hk.version "2.15";
    reason = "nixpkgs ships hk older than 2.15 (it has ${pkgs.hk.version})";
  };

  # A new nix-darwin power option is read before these lists grow: it may
  # set pmset per power source.
  WA-007 = {
    holds =
      builtins.attrNames mac.options.power == [
        "restartAfterFreeze"
        "restartAfterPowerFailure"
        "sleep"
      ]
      &&
        builtins.attrNames mac.options.power.sleep == [
          "allowSleepByPowerButton"
          "computer"
          "display"
          "harddisk"
        ];
    reason = "nix-darwin's power options set no pmset value per power source (their list is unchanged)";
  };
}
