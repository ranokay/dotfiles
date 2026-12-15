# One canary per docs/workarounds.md entry whose reason a machine can see,
# keyed by its ID: `holds` is true while the upstream behaviour that needs the
# workaround is still there. The `workaround-canaries` check fails when an
# input update removes a reason, so the update that makes a workaround
# unnecessary is the one that names it. An entry checked by its own flake
# check, or by hand, has no canary here (see its **Check:** line).
#
# A canary never fails evaluation: an upstream file, option or package that
# moved reads as a reason gone, so the check names the workaround to read.
{
  lib,
  pkgs,
  self,
  mac,
}:
let
  inherit (self) inputs;
  # No lines when the file is gone.
  lines =
    file: lib.optionals (builtins.pathExists file) (lib.splitString "\n" (builtins.readFile file));
  matches = pattern: line: builtins.match pattern line != null;
  # Whether some line matching `marker` has a line matching `want` within
  # `within` lines of it, before or after.
  near =
    file: marker: want: within:
    let
      all = lines file;
      last = builtins.length all - 1;
      line = builtins.elemAt all;
      markers = builtins.filter (i: matches marker (line i)) (lib.range 0 last);
      around = i: lib.range (lib.max 0 (i - within)) (lib.min last (i + within));
    in
    lib.any (i: lib.any (j: matches want (line j)) (around i)) markers;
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
    holds = lib.attrByPath [ "programs" "ssh" "enableDefaultConfig" "default" ] false hmOptions == true;
    reason = "Home Manager's programs.ssh.enableDefaultConfig exists and defaults to true";
  };

  # A new nix-homebrew option is read before this list grows: it may be the
  # taps environment or the setup script.
  WA-004 = {
    holds =
      builtins.attrNames (mac.options.nix-homebrew or { }) == [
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
    reason = "nix-homebrew's options are the reviewed list, and none sets its taps environment";
  };

  # A removed or throwing nixpkgs hk still needs the pinned release.
  WA-005 =
    let
      nixpkgs = builtins.tryEval (pkgs.hk.version or null);
      version = if nixpkgs.success then nixpkgs.value else null;
    in
    {
      holds = version == null || lib.versionOlder version "2.15";
      reason = "nixpkgs ships no hk 2.15 or later (it has ${toString version})";
    };

  # A new nix-darwin power option is read before these lists grow: it may
  # set pmset per power source.
  WA-007 = {
    holds =
      builtins.attrNames (mac.options.power or { }) == [
        "restartAfterFreeze"
        "restartAfterPowerFailure"
        "sleep"
      ]
      &&
        builtins.attrNames (mac.options.power.sleep or { }) == [
          "allowSleepByPowerButton"
          "computer"
          "display"
          "harddisk"
        ];
    reason = "nix-darwin's power options are the reviewed lists, and none sets pmset per power source";
  };
}
