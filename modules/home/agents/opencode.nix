{
  config,
  inputs,
  pkgs,
  ...
}:
let
  inherit (pkgs.stdenv.hostPlatform) system;
  opencode2 = inputs.llm-agents.packages.${system}.opencode2;
  # The wrapper keeps opencode2's version and meta, so `mac inventory` lists
  # it as the llm-agents package it is.
  opencode =
    pkgs.runCommand "opencode2-compat"
      {
        inherit (opencode2) version;
        meta = opencode2.meta // {
          mainProgram = "opencode";
        };
      }
      ''
        mkdir -p "$out/bin"
        ln -s ${opencode2}/bin/opencode2 "$out/bin/opencode"
        ln -s ${opencode2}/bin/opencode2 "$out/bin/opencode2"
      '';
in
{
  programs.opencode = {
    enable = true;
    package = opencode;

    # The shared MCP servers go to a separate home-manager.json that
    # OPENCODE_CONFIG loads over the global file, so OpenCode keeps writing
    # its own ~/.config/opencode/opencode.json.
    mutableSettings = true;
    enableMcpIntegration = true;
  };

  # OpenCode reaches the shared MCP servers only through that variable, so a
  # Home Manager release that stopped setting it fails here instead of
  # leaving OpenCode without them.
  assertions = [
    {
      assertion =
        (config.home.sessionVariables.OPENCODE_CONFIG or null)
        == "${config.xdg.configHome}/opencode/home-manager.json"
        && config.xdg.configFile ? "opencode/home-manager.json";
      message = "programs.opencode no longer writes opencode/home-manager.json and points OPENCODE_CONFIG at it, so OpenCode would miss the shared MCP servers";
    }
  ];
}
