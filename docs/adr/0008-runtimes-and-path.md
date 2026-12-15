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
comes from a pinned upstream release rather than nixpkgs
([ADR 0016](0016-pinned-release-binaries.md)), and hk from nixpkgs. PATH is Nix first, then only
`~/.local/bin` and `~/.kiri/bin`.

## Alternatives considered

- **Global mise tools.** Twenty tools pinned to `latest` is the problem, and
  shims shadow Nix.
- **Global Python or Ruby.** The language version belongs to the project.
- **Per-editor tool installers.** A second owner for linters and formatters.
- **Installer-appended PATH directories.** Unreviewed shadowing.

## Consequences

Built ([#5](https://github.com/ranokay/dotfiles/issues/5)): `nodejs` (LTS),
`bun`, `go`, `uv` and `rustup` come from nixpkgs; no global Python, Ruby, Java,
Zig or linter remains; `mise activate` no longer prepends its shims dir
(`activate_shims = false`); PATH appends only `~/.local/bin` and
`~/.kiri/bin`; and `mac clean --mise` prunes the tool versions no project
selects (`mise prune`) and removes the shims dir. The hook linters come from this repository's flake
devShell because mise cannot install `nixfmt`, `statix` or `deadnix`; the
gate and the hook share one `lintTools` definition, and since
[#54](https://github.com/ranokay/dotfiles/issues/54) one `treefmt.nix`
([ADR 0018](0018-formatting.md)).

The invariant is gate-enforced rather than remembered:
`checks.aarch64-darwin.mise-activation` reads the evaluated Home Manager
result and fails when `programs.mise.enableZshIntegration` is off, when the
generated `~/.config/mise/config.toml` does not set
`settings.activate_shims = false`, or when a generated startup surface
(`~/.zshrc`, `~/.zshenv`, `programs.zsh.envExtra`, `home.sessionPath`,
`home.sessionVariables`, `home.sessionVariablesExtra`) adds a `mise/shims`
path ([#12](https://github.com/ranokay/dotfiles/issues/12)). Changed by
[#112](https://github.com/ranokay/dotfiles/pull/112): `hk` comes from nixpkgs
now that it ships 2.16, so mise alone remains a pinned upstream release.
