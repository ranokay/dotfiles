{ ... }:
{
  imports = [
    ./shell.nix
    ./git.nix
    ./defaults.nix
    ./scripts.nix
    ./agents
  ];

  home = {
    username = "ranokay";
    homeDirectory = "/Users/ranokay";
    stateVersion = "26.05";
    # nix-darwin and Home Manager both track master; the release-number check
    # compares branch labels, not compatibility.
    enableNixpkgsReleaseCheck = false;
  };
}
