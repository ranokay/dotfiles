# zsh is the only shell. Home Manager owns every rc file; no installer is
# allowed to append to them. PATH is assembled by Home Manager in `~/.zshenv`
# and never edited by hand.
{ config, ... }:
let
  home = config.home.homeDirectory;
in
{
  home.sessionVariablesExtra = ''
    export PATH="$PATH:${home}/.local/bin:${home}/.bun/bin:${home}/.local/share/sonarqube-cli/bin:${home}/.kiri/bin:${home}/.codeium/windsurf/bin:${home}/Library/Application Support/JetBrains/Toolbox/scripts"
  '';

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
        "...." = "cd ../../..";
        ll = "ls -lhF";
        la = "ls -lAhF";
        l = "ls -CF";
        md = "mkdir -p";
        dl = "cd \"$HOME/Downloads\"";
        c = "clear";
        o = "open .";
        path = "print -l -- $path";
        ports = "lsof -nP -iTCP -sTCP:LISTEN";
        zaliases = "\${EDITOR:-nano} ~/dotfiles/modules/home/shell.nix";
        reload-aliases = "source ~/.zshrc";
        reload-source = "source ~/.zshrc";

        g = "git";
        gst = "git status";
        gss = "git status -s";
        ga = "git add";
        gaa = "git add --all";
        gc = "git commit -v";
        gcmsg = "git commit -m";
        gd = "git diff";
        gds = "git diff --staged";
        gb = "git branch";
        gco = "git checkout";
        gcb = "git checkout -b";
        gsw = "git switch";
        gsc = "git switch -c";
        gf = "git fetch";
        gl = "git pull";
        gp = "git push";
        glo = "git log --oneline --decorate";
        glog = "git log --oneline --decorate --graph -20";
        gsu = "git submodule update --init --recursive";
        gwt = "git worktree list";
        lg = "lazygit";

        dco = "docker compose";
        dcu = "docker compose up -d";
        dcd = "docker compose down";
        dcl = "docker compose logs -f --tail=100";
        dcb = "docker compose build";
        dcps = "docker compose ps";
        dps = "docker ps";
        dpa = "docker ps -a";
        ddf = "docker system df";

        bi = "bun install";
        br = "bun run";
        bd = "bun run dev";
        bapi = "bun run dev:api";
        bui = "bun run dev:ui";
        ball = "bun run dev:all";

        ur = "uv run";
        us = "uv sync";
        mr = "mise run";
        ml = "mise list";

        bup = "/opt/homebrew/bin/brew update";
        bout = "/opt/homebrew/bin/brew outdated";
        bug = "/opt/homebrew/bin/brew upgrade";

        oc = "opencode";
        coc = "caveman opencode";
        ccode = "code .";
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
      settings = builtins.fromTOML (builtins.readFile ./starship.toml);
    };

    zoxide = {
      enable = true;
      enableZshIntegration = true;
    };

    fzf = {
      enable = true;
      enableZshIntegration = true;
      historyWidget.command = "";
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
