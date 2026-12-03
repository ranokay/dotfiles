# Human git operations use SSH. Agents authenticate with `gh` over HTTPS, so
# no insteadOf rewrite is configured: it would hijack their clones.
{ ... }:
{
  programs = {
    git = {
      enable = true;
      hooks.pre-push = ../../hooks/pre-push;
      settings = {
        user = {
          name = "ranokay";
          email = "github@ranokay.com";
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
