# Nix-first ownership boundaries

The machine has one owner per artifact: nix-darwin and Home Manager declare system state, dotfiles and CLI/TUI tools; Determinate Nix owns the daemon, store and garbage collector; nix-homebrew declares casks but not formulae; mise is project-scoped; and tools without a deterministic Darwin package are explicit manual exceptions. This replaces competing installers and PATH writers with a pinned flake, generation rollback and drift reporting.
