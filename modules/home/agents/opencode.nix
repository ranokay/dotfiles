{
  config,
  inputs,
  pkgs,
  ...
}:
{
  programs.opencode = {
    enable = true;
    # OpenCode 2 from its own GitHub release, the package llm-agents names
    # `opencode`.
    package = inputs.llm-agents.packages.${pkgs.stdenv.hostPlatform.system}.opencode;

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
