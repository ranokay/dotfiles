# macbar, the menu bar item that reads `mac … --json`
# ([ADR 0020](../../docs/adr/0020-macbar.md)): a launchd agent runs the pinned
# bundle from the store with the settings below, and Warp Tab Configs and
# Terminal .command scripts carry the commands its menu opens, so Touch ID and
# confirmations stay in a terminal. The preferences its Settings window edits
# live in `modules/home/macbar.json` in the checkout
# ([ADR 0022](../../docs/adr/0022-macbar-preferences.md)).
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

  # The arguments behind each menu action, by the name macbar's settings and
  # Warp's Tab Config file both use. Both terminals derive from this set.
  commands = {
    apply = [ "apply" ];
    diff = [ "diff" ];
    doctor = [ "doctor" ];
    # Pull and apply…, offered while the checkout is behind GitHub.
    pull = [
      "apply"
      "--pull"
    ];
  };
  commandText = args: "mac ${lib.concatStringsSep " " args}";

  # Warp matches the name in warp://tab_config/mac_<name> against the file
  # stem.
  tabConfig = name: args: {
    name = ".warp/tab_configs/mac_${name}.toml";
    value.text = ''
      name = ${builtins.toJSON (commandText args)}

      [[panes]]
      id = "main"
      type = "terminal"
      directory = ${builtins.toJSON checkout}
      commands = [${builtins.toJSON (commandText args)}]
    '';
  };

  # Terminal runs a .command file with its shebang's shell, not the login
  # shell Terminal starts for it, so the script names `mac` by its absolute
  # profile path instead of relying on PATH.
  terminalCommand =
    name: args:
    pkgs.writeShellScript "mac-${name}.command" ''
      set -euo pipefail
      cd ${lib.escapeShellArg checkout}
      exec ${lib.escapeShellArg "${config.home.profileDirectory}/bin/mac"} ${lib.escapeShellArgs args}
    '';

  # The declared settings: the preferences path and the terminals and editors
  # macbar can use. The preferences themselves live in
  # `modules/home/macbar.json`, which macbar reads from the checkout at
  # runtime; only this file is built, so changing a preference never changes
  # the closure and needs no build or `mac apply`.
  settings = pkgs.writeText "macbar-settings.json" (
    builtins.toJSON {
      preferences = "modules/home/macbar.json";
      terminals = {
        Terminal = {
          bundle_id = "com.apple.Terminal";
          actions = lib.mapAttrs (name: args: {
            run = [
              "/usr/bin/open"
              "-a"
              "Terminal"
              (terminalCommand name args)
            ];
          }) commands;
        };
        Warp = {
          bundle_id = "dev.warp.Warp-Stable";
          actions = lib.mapAttrs (name: _: {
            open = "warp://tab_config/mac_${name}?new_window=true";
          }) commands;
        };
      };
      # Editors start through /usr/bin/open, not their CLI launchers: a CLI
      # started by macbar takes launchd's bare environment, while an app
      # started by open reads the login shell's environment.
      editors = {
        "VS Code" = {
          bundle_id = "com.microsoft.VSCode";
          run = [
            "/usr/bin/open"
            "-n"
            "-b"
            "com.microsoft.VSCode"
            "--args"
            "--goto"
            "{file}"
          ];
        };
        Zed = {
          bundle_id = "dev.zed.Zed";
          run = [
            "/usr/bin/open"
            "zed://file{file}"
          ];
        };
      };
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
