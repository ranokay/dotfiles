# zsh is the only shell. Home Manager owns every rc file; no installer is
# allowed to append to them. PATH is assembled by Home Manager in `~/.zshenv`
# and never edited by hand.
{ ... }:
{
  programs = {
    zsh = {
      enable = true;
      enableCompletion = true;
      autosuggestion.enable = true;
      syntaxHighlighting.enable = true;

      history = {
        size = 100000;
        save = 100000;
        share = true;
        extended = true;
        ignoreDups = true;
        ignoreSpace = true;
        expireDuplicatesFirst = true;
      };

      shellAliases = {
        ".." = "cd ..";
        "..." = "cd ../..";
        g = "git";
        gs = "git status --short --branch";
        gd = "git diff";
        gl = "git log --oneline --graph --decorate -20";
      };

      initContent = ''
        setopt no_beep
        setopt interactive_comments
        unsetopt flow_control
        bindkey -e
      '';
    };

    starship = {
      enable = true;
      enableZshIntegration = true;
      settings = {
        add_newline = false;
        format = "$directory$git_branch$git_status$nix_shell$cmd_duration$line_break$character";
        directory.truncation_length = 3;
        cmd_duration.min_time = 2000;
      };
    };

    zoxide = {
      enable = true;
      enableZshIntegration = true;
    };

    fzf = {
      enable = true;
      enableZshIntegration = true;
    };

    direnv = {
      enable = true;
      enableZshIntegration = true;
      nix-direnv.enable = true;
    };
  };

  home.sessionVariables = {
    EDITOR = "nvim";
    VISUAL = "nvim";
    PAGER = "less";
    LESS = "-FRX";
    CLICOLOR = "1";
  };
}
