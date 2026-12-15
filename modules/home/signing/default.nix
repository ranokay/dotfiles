# Commit signing through a 1Password service account (ADR 0019, WA-010).
# The private key exists only in 1Password and in a dedicated ssh-agent's
# memory; nothing here asks the desktop app, so signing never waits for
# Touch ID.
{
  lib,
  pkgs,
  vars,
  ...
}:
let
  inherit (vars) signing;
  inherit (signing) socket;

  gitSshSign = pkgs.writeShellApplication {
    name = "git-ssh-sign";
    runtimeInputs = [
      pkgs._1password-cli
      pkgs.openssh
    ];
    runtimeEnv = {
      SIGNING_SOCKET = socket;
      SIGNING_KEY = signing.publicKey;
      SIGNING_REF = "op://${signing.vault}/${signing.item}/private key?ssh-format=openssh";
      SIGNING_KEYCHAIN_ITEM = signing.keychainItem;
      SECURITY = "/usr/bin/security";
    };
    text = builtins.readFile ./git-ssh-sign.sh;
  };

  # ~/Library/Logs exists for every macOS user, inside the 0700 ~/Library;
  # launchd creates and opens the file before this script runs.
  log = "${vars.homeDirectory}/Library/Logs/signing-ssh-agent.log";

  # A stale socket from a crash would make ssh-agent refuse to bind. Each
  # start copies the last run's output to .1 and empties the log: a failure
  # survives the restart that clears it, and a restart loop grows neither file.
  # cp, not mv: launchd's open descriptor would follow a renamed file.
  signingAgent = pkgs.writeShellScript "signing-ssh-agent" ''
    umask 077
    if [ -s ${lib.escapeShellArg log} ]; then cp ${lib.escapeShellArg log} ${lib.escapeShellArg "${log}.1"}; fi
    : >${lib.escapeShellArg log}
    mkdir -p ${lib.escapeShellArg (dirOf socket)}
    rm -f ${lib.escapeShellArg socket}
    exec ${pkgs.openssh}/bin/ssh-agent -D -a ${lib.escapeShellArg socket}
  '';
in
{
  programs.git.settings = {
    # A literal key: git passes it to ssh-keygen with -U, so the agent signs.
    user.signingkey = "key::${signing.publicKey}";
    commit.gpgsign = true;
    gpg = {
      format = "ssh";
      ssh = {
        program = lib.getExe gitSshSign;
        allowedSignersFile = "~/.ssh/allowed_signers";
      };
    };
  };

  home.file.".ssh/allowed_signers".text = "${vars.email} ${signing.publicKey}\n";

  launchd.agents.signing-ssh-agent = {
    enable = true;
    config = {
      ProgramArguments = [ "${signingAgent}" ];
      RunAtLoad = true;
      KeepAlive = true;
      # A socket that cannot be bound restarts every ten seconds (launchd's
      # default throttle); the reason lands here instead of nowhere.
      StandardErrorPath = log;
    };
  };
}
