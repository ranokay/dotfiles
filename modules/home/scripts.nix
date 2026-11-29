# The `mac` CLI and its nightly agent sync. The script sources live in
# `scripts/` so shellcheck sees them; here they are packaged with pinned
# runtime tools and the docs path baked in.
{ config, pkgs, ... }:
let
  common = with pkgs; [
    coreutils
    findutils
    git
    gnugrep
    gnused
    jq
  ];

  doctor = pkgs.writeShellApplication {
    name = "mac-doctor";
    runtimeInputs = common;
    text = builtins.readFile ../../scripts/doctor.sh;
  };

  mac = pkgs.writeShellApplication {
    name = "mac";
    runtimeInputs = common ++ [ doctor ];
    text = builtins.replaceStrings [ "@DOCS@" ] [ "${../../docs}" ] (
      builtins.readFile ../../scripts/mac.sh
    );
  };
in
{
  home.packages = [ mac ];

  # Bumps only the llm-agents input, four in the morning, and skips while a
  # Factory Run or another rebuild is in flight.
  launchd.agents.agents-update = {
    enable = true;
    config = {
      ProgramArguments = [
        "${mac}/bin/mac"
        "agents"
        "sync"
        "--auto"
      ];
      StartCalendarInterval = [
        {
          Hour = 4;
          Minute = 0;
        }
      ];
      EnvironmentVariables.GIT_TERMINAL_PROMPT = "0";
      ProcessType = "Background";
      LowPriorityIO = true;
      StandardOutPath = "${config.home.homeDirectory}/Library/Logs/mac-agents.log";
      StandardErrorPath = "${config.home.homeDirectory}/Library/Logs/mac-agents.log";
    };
  };
}
