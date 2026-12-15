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
  # The login items dump is machine policy so the root daemon that writes it
  # and `mac doctor` that reads it cannot drift. Root runs sfltool without a
  # user authorization dialog ([ADR 0021](../docs/adr/0021-login-items-dump.md)).
  loginItemsDump = "/var/db/mac/login-items.txt";

  # Power, per source as pmset keeps it (nix-darwin's power.sleep sets one
  # value for every source). On battery the display sleeps after 2 minutes to
  # save charge, on the adapter after 10; the computer's sleep timer is 1
  # minute on both, and Power Nap keeps mail, backups and updates current
  # while asleep. Activation applies these and `mac doctor` reports drift.
  power = {
    battery = {
      displaysleep = 2;
      sleep = 1;
      powernap = 1;
    };
    ac = {
      displaysleep = 10;
      sleep = 1;
      powernap = 1;
    };
  };

  # Xcode, installed by hand (docs/manual.md). When it is there, activation
  # selects it over the Command Line Tools and installs its system components
  # (first launch), so it never prompts; `mac doctor` reports either missing.
  xcode = "/Applications/Xcode.app";

  # Homebrew cleanup at activation: true is `zap`, which removes what the
  # flake does not declare, with its data ([ADR 0007](../docs/adr/0007-homebrew.md)).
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
