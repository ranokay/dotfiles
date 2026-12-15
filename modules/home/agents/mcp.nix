# The MCP servers every agent shares, declared once (ADR 0002): Claude Code,
# Codex and OpenCode each opt in with `enableMcpIntegration`, so a server
# added here reaches all three. A server one agent installs for itself (Codex
# Computer Use, the ChatGPT app's node_repl) stays in that agent's own file.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  home = config.home.homeDirectory;
  # REA's MCP server at an exact release. Its bin runs `env node`, so naming
  # npx by store path is not enough: an agent started outside a login shell
  # has no Node on PATH. The global Node (ADR 0008) goes first on PATH.
  rea = pkgs.writeShellApplication {
    name = "rea-mcp";
    runtimeInputs = [ pkgs.nodejs ];
    text = ''exec npx -y rea-agents@6.5.0 mcp "$@"'';
  };
in
{
  # Ghidra for REA above and by hand; nixpkgs builds it from source, and the
  # binary cache serves it, so the build budget is unchanged.
  home.packages = [ pkgs.ghidra ];

  programs.mcp = {
    enable = true;
    servers = {
      # Local, from nixpkgs, rather than the hosted endpoint: a header cannot
      # read a file, but an environment variable can, so the API key lives in
      # one 0600 file outside the repository (docs/runbook.md) instead of in
      # three agents' configs. Without the file it runs keyless, rate-limited.
      context7 = {
        command = lib.getExe pkgs.context7-mcp;
        env.CONTEXT7_API_KEY.file = "${home}/.config/mcp/context7.key";
      };
      # Cua's CLI and CuaDriver's link in ~/.local/bin are manual binaries
      # (modules/home/mac/manual-binaries.nix); the cuadriver cask owns the app.
      cua = {
        command = "${home}/.local/bin/cua";
        args = [ "mcp" ];
      };
      cua-driver = {
        command = "${home}/.local/bin/cua-driver";
        args = [ "mcp" ];
      };
      # Its Ghidra tools run the Ghidra installed above.
      rea = {
        command = lib.getExe rea;
        env.GHIDRA_INSTALL_DIR = "${pkgs.ghidra}/lib/ghidra";
      };
    };
  };
}
