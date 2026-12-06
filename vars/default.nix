# Machine identity and policy switches. Every module reads these values; no
# other file holds a literal username, full name, email, home directory or
# hostname, and a switch that flips one line of a module lives here too.
let
  home = "/Users/ranokay";
in
{
  username = "ranokay";
  fullName = "Yuuta";
  email = "github@ranokay.com";
  homeDirectory = home;
  hostname = "mac";

  # Spotlight exclusions enforced at activation: /nix is its own APFS volume,
  # which the Nix installer mounts nobrowse so Spotlight never indexes it;
  # ~/Developer is a folder, so it goes through Spotlight's privacy list.
  # Activation and `mac doctor` read this one list.
  spotlightPaths = [
    "/nix"
    "${home}/Developer"
  ];
  # The status path is machine policy so activation and doctor cannot drift.
  # The generation key is `readlink -f /run/current-system` on both sides.
  spotlightStatus = "/var/db/mac/spotlight.json";

  # Homebrew cleanup is `zap`: activation uninstalls every cask that
  # homebrew.casks does not declare, deletes its data, and uninstalls App
  # Store apps whose ids are not in homebrew.masApps (while at least one is
  # declared; with an empty masApps Homebrew skips App Store cleanup). Flipped for
  # [#25](https://github.com/ranokay/dotfiles/issues/25) with all four
  # preconditions met: (1) `t3-code` was gone, (2) `mac diff` showed no drift
  # and no removals, (3) `mac doctor` exited 0, and (4) the zap audit on the
  # pinned tap found no declared cask reaching a manual app's data
  # (ADR 0007). Dropping a cask from homebrew.casks now zaps its data at the
  # next `mac apply`.
  homebrewZap = true;

  # Commit signing (ADR 0019). None of these is a secret: the public key, the
  # 1Password vault and item IDs (IDs survive a rename), the name of the login
  # Keychain item that holds the read-only service account token, and the
  # socket the launchd agent binds and doctor queries.
  signing = {
    publicKey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIA27dpaN591OkDH5UJ+o+xXOi6D17PDrQsMKWQtPLx7R";
    vault = "g7arqsta5nfz7ffkgmwiqqa7ze";
    item = "ye5rx5jwvxgnqdjmnlg55f745m";
    keychainItem = "mac.signing.op-token";
    socket = "${home}/.ssh/agent/signing.sock";
  };
}
