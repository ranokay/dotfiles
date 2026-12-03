# Global runtimes, minimal PATH

Status: Accepted

## Context

Global mise tools pinned to `latest` shadowed Nix: mise shims came first on
PATH, roughly 6 GB of orphaned global installs sat in `~/.local/share/mise`,
and the `npx` shim had no node behind it. The PATH tail also carried four
directories from other installers.

## Decision

nixpkgs provides the global runtimes: node LTS, bun, go, `uv` (which manages
Python) and `rustup` (which honours a per-project `rust-toolchain.toml`). There
is no global Python, Ruby, Java or Zig, and no global linter. Every other
runtime and every linter or formatter is per project through mise and hk. mise
itself comes from a pinned upstream release rather than nixpkgs
([ADR 0016](0016-pinned-release-binaries.md)); hk remains a candidate for the
same treatment if nixpkgs falls behind. PATH is Nix first, then only
`~/.local/bin` and `~/.kiri/bin`.

## Alternatives considered

- **Global mise tools.** Twenty tools pinned to `latest` is the problem, and
  shims shadow Nix.
- **Global Python or Ruby.** The language version belongs to the project.
- **Per-editor tool installers.** A second owner for linters and formatters.
- **Installer-appended PATH directories.** Unreviewed shadowing.

## Consequences

Not built yet: [#5](https://github.com/ranokay/dotfiles/issues/5) adds the
runtimes, removes the shims and the orphaned installs, trims PATH and drops
the leftover aliases. Today `packages.nix` has `uv` and some linters but no
node, bun, go or rustup, and `shell.nix` appends six directories, four beyond
the allowed two.
