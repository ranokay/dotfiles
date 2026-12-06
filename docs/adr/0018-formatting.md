# Every file is formatted and linted through treefmt-nix

Status: Accepted

## Context

nixfmt formatted the Nix files, and statix, deadnix and shellcheck each had
their own flake check and their own pre-commit step. About 3,000 lines of bash
were linted but never formatted; Markdown, YAML, JSON and TOML had no
formatter; nothing checked spelling in about 1,500 lines of prose; and the
cask and exception lists drifted out of order. Pre-commit started
`nix develop` five times per commit.

## Decision

[treefmt-nix](https://github.com/numtide/treefmt-nix) is a flake input and
`treefmt.nix` is the one configuration. Formatters: nixfmt, shfmt
(`-i 2 -ci`, without `-s` so formatting never rewrites expressions, and
including the extensionless `mise-tasks/mac/*`), taplo, prettier for
Markdown, YAML and JSON, and keep-sorted for the blocks that carry its
markers. Checkers: statix (fix, then check, so lints without an automatic fix
still fail), deadnix, shellcheck, and typos in check-only mode with its
allowlist in `typos.toml`. `nix fmt`, `checks.formatting` and the single hk
pre-commit step all run the same wrapper. Test fixtures are excluded because
they are byte-exact inputs.

## Alternatives considered

- **alejandra.** Faster, but nixfmt is the official formatter (RFC 166) that
  nixpkgs, Home Manager and nix-darwin use; speed does not matter at 25 files.
- **dprint.** One Rust tool that could also replace taplo, but it needs more
  configuration and plugins; prettier is the common default.
- **prettier for YAML and JSON only.** Avoids Markdown table padding churn,
  but leaves the docs inconsistent.
- **A plain `treefmt.toml`.** The formatters would not be pinned by the flake
  ([ADR 0008](0008-runtimes-and-path.md)).
- **`pkl format` for `hk.pkl`.** nixpkgs' `pkl` runs on a JDK, about 126 MiB,
  to format one file `hk validate --deny-warnings` already checks.
- **One hk step per tool.** Five `nix develop` starts per commit.

## Consequences

Built ([#54](https://github.com/ranokay/dotfiles/issues/54)). prettier pads
Markdown tables, so editing one cell can re-pad a whole table. A new file type
gets its formatter in `treefmt.nix` or stays unformatted on purpose; no tool
is installed globally to format it.
