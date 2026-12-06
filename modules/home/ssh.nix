# Home Manager owns ~/.ssh/config (ADR 0019). Hosts this public repository
# must not name live in ~/.ssh/config.d/, which nothing here writes.
_:
let
  onePasswordAgent = "~/Library/Group Containers/2BUA8C4S2C.com.1password/t/agent.sock";
in
{
  programs.ssh = {
    enable = true;
    # Home Manager's implicit defaults are deprecated (WA-003); the "*" block
    # below states the ones kept.
    enableDefaultConfig = false;
    includes = [ "~/.ssh/config.d/*" ];
    settings = {
      # SSH authentication stays on the 1Password agent: Touch ID once per
      # app until 1Password locks. Factory's bootstrap reads a github.com
      # block through this socket as already set up and leaves the file
      # alone.
      "github.com" = {
        HostName = "github.com";
        User = "git";
        IdentityAgent = ''"${onePasswordAgent}"'';
        IdentitiesOnly = "no";
      };
      "*" = {
        ForwardAgent = "no";
        # Notice a dead connection within three minutes instead of hanging.
        ServerAliveInterval = 60;
        ServerAliveCountMax = 3;
      };
    };
  };
}
