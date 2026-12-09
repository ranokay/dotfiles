# Home Manager owns ~/.ssh/config (ADR 0019). Hosts this public repository
# must not name live in ~/.ssh/config.d/, which nothing here writes.
{ pkgs, ... }:
let
  onePasswordAgent = "~/Library/Group Containers/2BUA8C4S2C.com.1password/t/agent.sock";

  # GitHub's published host keys, as `gh api meta --jq .ssh_keys` lists them
  # (https://docs.github.com/en/authentication/keeping-your-account-and-data-secure/githubs-ssh-key-fingerprints).
  # Pinned, a changed key fails the connection instead of a first-use prompt
  # or a stale ~/.ssh/known_hosts entry deciding; a rotation means updating
  # these lines from that same list.
  githubKnownHosts = pkgs.writeText "github-known-hosts" ''
    github.com ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIOMqqnkVzrm0SdG6UOoqKLsabgH5C9okWi0dh2l9GKJl
    github.com ecdsa-sha2-nistp256 AAAAE2VjZHNhLXNoYTItbmlzdHAyNTYAAAAIbmlzdHAyNTYAAABBBEmKSENjQEezOmxkZMy7opKgwFB9nkt5YRrYMjNuG5N87uRgg6CLrbo5wAdT/y6v0mKV0U2w0WZ2YB/++Tpockg=
    github.com ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAABgQCj7ndNxQowgcQnjshcLrqPEiiphnt+VTTvDP6mHBL9j1aNUkY4Ue1gvwnGLVlOhGeYrnZaMgRK6+PKCUXaDbC7qtbW8gIkhL7aGCsOr/C56SJMy/BCZfxd1nWzAOxSDPgVsmerOBYfNqltV9/hWCqBywINIR+5dIg6JTJ72pcEpEjcYgXkE2YEFXV1JHnsKgbLWNlhScqb2UmyRkQyytRLtL+38TGxkxCflmO+5Z8CSSNY7GidjMIZ7Q4zMjA2n1nGrlTDkzwDCsw+wqFPGQA179cnfGWOWRVruj16z6XyvxvjJwbz0wQZ75XK5tKSb7FNyeIEs4TT4jk+S4dhPeAUC5y+bDYirYgM4GC7uEnztnZyaVWQ7B381AK4Qdrwt51ZqExKbQpTUNn+EjqoTwvqNj4kqx5QUCI0ThS/YkOxJCXmPUWZbhjpCg56i+2aB6CmK2JGhn57K5mj0MNdBXA4/WnwH6XoPWJzK5Nyu2zB3nAZp+S5hpQs+p1vN1/wsjk=
  '';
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
        # Only the pinned keys are trusted for GitHub, and the file is a
        # read-only store path, so ssh never learns another key into it.
        UserKnownHostsFile = "${githubKnownHosts}";
        StrictHostKeyChecking = "yes";
        UpdateHostKeys = "no";
        # One connection serves every git fetch and push for ten minutes
        # after the last one: no handshake, and no agent round trip, each
        # time. %C hashes the connection so the socket path stays short.
        ControlMaster = "auto";
        ControlPath = "~/.ssh/cm-%C";
        ControlPersist = "10m";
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
