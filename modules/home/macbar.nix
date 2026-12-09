# macbar, the menu bar item that reads `mac … --json`
# ([ADR 0020](../../docs/adr/0020-macbar.md)): a launchd agent runs the pinned
# bundle from the store, and four Warp Tab Configs carry the commands its
# menu opens, so Touch ID and confirmations stay in a terminal.
{
  config,
  inputs,
  lib,
  pkgs,
  ...
}:
let
  macbar = inputs.self.packages.${pkgs.stdenv.hostPlatform.system}.macbar;
  home = config.home.homeDirectory;
  # The checkout `mac` itself defaults to; macbar runs every command there.
  checkout = "${home}/dotfiles";

  # ~/Library/Logs exists for every macOS user, inside the 0700 ~/Library;
  # launchd creates and opens the file before this script runs.
  log = "${home}/Library/Logs/macbar.log";

  # Each start copies the last run's output to .1 and empties the log, as the
  # signing agent does: a crash survives the restart that follows it, and
  # neither file grows past one run. exec keeps launchd's pid, so the exit
  # status KeepAlive reads is macbar's own.
  agent = pkgs.writeShellScript "macbar-agent" ''
    if [ -s ${lib.escapeShellArg log} ]; then cp ${lib.escapeShellArg log} ${lib.escapeShellArg "${log}.1"}; fi
    : >${lib.escapeShellArg log}
    exec ${macbar}/Applications/Macbar.app/Contents/MacOS/macbar \
      --mac ${lib.escapeShellArg "${config.home.profileDirectory}/bin/mac"} \
      --checkout ${lib.escapeShellArg checkout}
  '';

  # The menu opens warp://tab_config/mac_<name>?new_window=true; Warp
  # matches that name against the file stem.
  tabConfig = name: command: {
    name = ".warp/tab_configs/mac_${name}.toml";
    value.text = ''
      name = ${builtins.toJSON command}

      [[panes]]
      id = "main"
      type = "terminal"
      directory = ${builtins.toJSON checkout}
      commands = [${builtins.toJSON command}]
    '';
  };
in
{
  home.file = builtins.listToAttrs (
    lib.mapAttrsToList tabConfig {
      apply = "mac apply";
      diff = "mac diff";
      doctor = "mac doctor";
      # Pull and apply…, offered while the checkout is behind GitHub.
      pull = "mac apply --pull";
    }
  );

  launchd.agents.macbar = {
    enable = true;
    config = {
      ProgramArguments = [ "${agent}" ];
      RunAtLoad = true;
      # Restart after a crash only, so Quit lasts until the next login.
      KeepAlive.SuccessfulExit = false;
      # A menu bar app the user clicks: Interactive gives it an app's resource
      # limits rather than a background job's.
      ProcessType = "Interactive";
      # launchd's own PATH holds only the OS directories; `mac` and the tools
      # its tasks call live in the Nix profiles, ahead of them as in a shell.
      EnvironmentVariables.PATH = lib.concatStringsSep ":" [
        "${config.home.profileDirectory}/bin"
        "/run/current-system/sw/bin"
        "/nix/var/nix/profiles/default/bin"
        "/usr/local/bin"
        "/usr/bin"
        "/bin"
        "/usr/sbin"
        "/sbin"
      ];
      StandardErrorPath = log;
    };
  };
}
