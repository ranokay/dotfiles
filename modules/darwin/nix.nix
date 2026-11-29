# Determinate Nix owns the daemon, the store, GC and upgrades.
# Setting this module also disables nix-darwin's own nix management
# (`nix.enable = false`), so never configure `nix.gc` or `nix.optimise` here.
{ ... }:
{
  determinateNix.enable = true;

  # Prebuilt llm-agents binaries (codex, claude-code, ...). Without this the
  # gate compiles them from source.
  determinateNix.customSettings = {
    extra-substituters = [ "https://cache.numtide.com" ];
    extra-trusted-public-keys = [ "niks3.numtide.com-1:DTx8wZduET09hRmMtKdQDxNNthLQETkc/yaX7M4qK0g=" ];
  };
}
