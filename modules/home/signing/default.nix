# Commit signing through a 1Password service account (ADR 0019). The private
# key exists only in 1Password and in a dedicated ssh-agent's memory; nothing
# here asks the desktop app, so signing never waits for Touch ID.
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

  # ~/Library/Logs exists for every macOS user; launchd opens the file.
  log = "${vars.homeDirectory}/Library/Logs/signing-ssh-agent.log";

  # A stale socket from a crash would make ssh-agent refuse to bind. Emptying
  # the log at each start keeps only the latest failure, so a restart loop
  # cannot grow it.
  signingAgent = pkgs.writeShellScript "signing-ssh-agent" ''
    : >${lib.escapeShellArg log}
    umask 077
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
