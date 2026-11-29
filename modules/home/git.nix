# Human git operations use SSH. Agents authenticate with `gh` over HTTPS, so
# no insteadOf rewrite is configured: it would hijack their clones.
{ ... }:
{
  programs = {
    git = {
      enable = true;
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

    # Provides the credential helper, so unattended `mac agents sync` pushes
    # never wait for a password prompt.
    gh = {
      enable = true;
      settings = {
        git_protocol = "https";
        prompt = "enabled";
      };
    };
  };
}
