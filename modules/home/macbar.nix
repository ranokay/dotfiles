# macbar, the menu bar item that reads `mac … --json`
# ([ADR 0020](../../docs/adr/0020-macbar.md)): a launchd agent runs the pinned
# bundle from the store with the settings below, and four Warp Tab Configs
# carry the commands its menu opens, so Touch ID and confirmations stay in a
# terminal.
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
  # launchd creates and opens the file before macbar starts. macbar's --log
  # copies the last run's output to .1 and empties the log at each start, so
  # a crash survives the restart that follows it and neither file grows past
  # one run.
  log = "${home}/Library/Logs/macbar.log";

  # The `mac` command behind each menu action, by the name macbar's settings
  # and Warp's Tab Config file both use.
  commands = {
    apply = "mac apply";
    diff = "mac diff";
    doctor = "mac doctor";
    # Pull and apply…, offered while the checkout is behind GitHub.
    pull = "mac apply --pull";
  };

  # Warp matches the name in warp://tab_config/mac_<name> against the file
  # stem.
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

  # macbar's docs/settings.md owns the format; the `macbar-settings` check
  # runs the agent's own macbar on this file with --check-settings. A store
  # path, so a change rewrites the agent and activation restarts macbar.
  settings = pkgs.writeText "macbar-settings.json" (
    builtins.toJSON {
      # The Settings window shows these read-only; its Edit… opens this file.
      declared_in = "modules/home/macbar.nix";
      checks = {
        # Wake, a new HEAD and a new generation already check at once, so
        # the timer only catches drift nothing announced.
        mac_minutes = 15;
        # `mac updates` asks GitHub, and update PRs open at most daily.
        github_minutes = 30;
      };
      notify = {
        # A failing doctor row is the one state worth interrupting for.
        doctor_fails = true;
        # Warnings already turn the icon to "something to do".
        doctor_warns = false;
        # The daily llm-agents PR merges itself once it passes, so this would
        # post every day for nothing to do.
        update_passing = false;
        # `mac apply` asks for the logout only in its terminal, which is easy
        # to close and forget.
        login_waiting = true;
        # The Map lists the failing rows first, each with its finding.
        click_opens = "map";
        # Only those failures post, and they should not wait for the morning.
        quiet_hours = null;
      };
      # Display only: every action below opens a Warp Tab Config.
      terminal = "Warp";
      actions = lib.mapAttrs (name: _: {
        open = "warp://tab_config/mac_${name}?new_window=true";
      }) commands;
      # The profile's `code` launcher (modules/home/packages.nix), by the
      # absolute path macbar's settings require.
      editor = {
        kind = "vscode";
        command = "${config.home.profileDirectory}/bin/code";
      };
      # A monochrome glyph like the rest of the menu bar, red only on a
      # problem.
      icon = "template";
    }
  );
in
{
  home.file = builtins.listToAttrs (lib.mapAttrsToList tabConfig commands);

  launchd.agents.macbar = {
    enable = true;
    config = {
      # The bundle's executable itself, with no shell in between: macOS
      # attributes its file access to Macbar, and the exit status KeepAlive
      # reads is macbar's own.
      ProgramArguments = [
        "${macbar}/Applications/Macbar.app/Contents/MacOS/macbar"
        "--mac"
        "${config.home.profileDirectory}/bin/mac"
        "--checkout"
        checkout
        "--log"
        log
        "--settings"
        "${settings}"
      ];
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
