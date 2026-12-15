# Human git operations use SSH. Agents authenticate with `gh` over HTTPS, so
# no insteadOf rewrite is configured: it would hijack their clones.
{ config, vars, ... }:
{
  programs = {
    git = {
      enable = true;
      # The Codacy editor extension writes these into every repository it
      # opens. They are a local copy of Codacy Cloud's rules, so they belong to
      # the editor, not to any one repository's .gitignore.
      ignores = [
        ".codacy/"
        ".github/instructions/codacy.instructions.md"
      ];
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
        core = {
          autocrlf = "input";
          # git status asks a per-repository daemon what changed instead of
          # walking the tree, and caches untracked directories.
          fsmonitor = true;
          untrackedCache = true;
        };
        column.ui = "auto";
        branch.sort = "-committerdate";
        tag.sort = "version:refname";
        help.autocorrect = "prompt";

        # Signing lives in ./signing (ADR 0019).

        # Git 2.54+ config-based hooks: what `hk install --global --mise`
        # writes, which the read-only global config cannot take from hk
        # itself (WA-009). One change: `hk` stays the Nix profile symlink
        # rather than `mise x hk`, so a repository without an hk pin does not
        # make mise a second owner (ADR 0009). `mise x` puts the repository's
        # pinned linters on PATH, because mise adds no shims (ADR 0008), and
        # the profile goes on PATH for shells that never ran `mise activate`
        # (agents, GUI git clients). Repos without hk.pkl exit silently.
        hook =
          let
            bin = "${config.home.profileDirectory}/bin";
            hk = event: args: {
              inherit event;
              command = "test \"\${HK:-1}\" = \"0\" || PATH=\"$PATH\":${bin} ${bin}/mise x -- ${bin}/hk run ${event} --from-hook${args}";
            };
          in
          {
            "hk-commit-msg" = hk "commit-msg" "";
            "hk-pre-commit" = hk "pre-commit" " --staged";
            "hk-pre-push" = hk "pre-push" "";
            "hk-prepare-commit-msg" = hk "prepare-commit-msg" "";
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
