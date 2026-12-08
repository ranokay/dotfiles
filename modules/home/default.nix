{
  config,
  lib,
  vars,
  ...
}:
{
  imports = [
    ./shell.nix
    ./packages.nix
    ./git.nix
    ./signing
    ./ssh.nix
    ./defaults.nix
    ./mac
    ./macbar.nix
    ./agents
  ];

  home = {
    inherit (vars) username homeDirectory;
    stateVersion = "26.05";
    # nix-darwin and Home Manager both track master; the release-number check
    # compares branch labels, not compatibility.
    enableNixpkgsReleaseCheck = false;
    activation.screenshots = lib.hm.dag.entryBefore [ "writeBoundary" ] ''
      run mkdir -p "${config.home.homeDirectory}/Pictures/Screenshots"
    '';
  };

  # Manuals are the bulk of a cold Home Manager build; nobody reads them here.
  manual = {
    manpages.enable = false;
    html.enable = false;
    json.enable = false;
  };
}
