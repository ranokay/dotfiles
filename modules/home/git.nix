# Human git operations use SSH. Agents authenticate with `gh` over HTTPS, so
# no insteadOf rewrite is configured: it would hijack their clones.
{ config, vars, ... }:
{
  programs = {
    git = {
      enable = true;
      settings = {
        user = {
          name = vars.username;
          inherit (vars) email;
        };
        init.defaultBranch = "main";
        pull.rebase = true;
        rebase.autoStash = true;
        push.autoSetupRemote = true;
        fetch.prune = true;
        merge.conflictStyle = "zdiff3";
        diff.algorithm = "histogram";
        rerere.enabled = true;
        core.editor = "nvim";
        core.autocrlf = "input";
        column.ui = "auto";
        branch.sort = "-committerdate";
        tag.sort = "version:refname";
        help.autocorrect = "prompt";

        # Commits are signed with the SSH key that also verifies them. The
        # key path is the only thing a machine needs to know; the key itself
        # is state in ~/.ssh, never in this repo.
        user.signingkey = "~/.ssh/id_ed25519_signing";
        commit.gpgsign = true;
        gpg = {
          format = "ssh";
          ssh = {
            program = "ssh-keygen";
            allowedSignersFile = "~/.ssh/allowed_signers";
          };
        };

        # Git 2.54+ config-based hooks, verbatim from `hk install --global`
        # against a scratch HOME (including hk's own `${HK:-1}` guard).
        # `hk` is the Nix profile symlink, so the entries survive upgrades;
        # repos without hk.pkl exit silently.
        hook = {
          "hk-pre-commit" = {
            event = "pre-commit";
            command = "test \"\${HK:-1}\" = \"0\" || ${config.home.profileDirectory}/bin/hk run pre-commit --from-hook --staged";
          };
          "hk-pre-push" = {
            event = "pre-push";
            command = "test \"\${HK:-1}\" = \"0\" || ${config.home.profileDirectory}/bin/hk run pre-push --from-hook";
          };
        };
      };
    };

    delta = {
      enable = true;
      enableGitIntegration = true;
      options = {
        navigate = true;
        line-numbers = true;
        side-by-side = false;
      };
    };

    gh = {
      enable = true;
      settings = {
        git_protocol = "https";
        prompt = "enabled";
        aliases.co = "pr checkout";
      };
    };
  };
}
