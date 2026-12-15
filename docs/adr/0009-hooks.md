# Git hooks come from hk, declared in Home Manager

Status: Accepted

## Context

`programs.git.hooks.pre-push` sets a global `core.hooksPath` into the Nix
store, which disables `.git/hooks` in every repository and makes pre-commit
refuse to install. Hooks differ per repository, and upstream forks ship their
own tooling.

## Decision

hk runs hooks for every repository ranokay owns. The entries use Git 2.54+
config-based hooks (`hook.hk-*`) declared in Home Manager, because the global
git config is a read-only Home Manager symlink and `hk install --global`
cannot write it. Repositories migrate to `hk.pkl` when touched; upstream forks
keep upstream's hooks. This repository's `hk.pkl` runs treefmt
([ADR 0018](0018-formatting.md)) on staged files, and `mise run check` before
push.

## Alternatives considered

- **A global `core.hooksPath`.** Breaks `.git/hooks` and pre-commit.
- **The pre-commit framework.** Adds a Python runtime and per-repository
  configuration.
- **Hand-written hooks in each repository.** Undiscoverable and duplicated.
- **`hk install --global`.** It cannot write the Home Manager symlink.

## Consequences

Built ([#5](https://github.com/ranokay/dotfiles/issues/5)): `hk` comes from
nixpkgs, the global `hook.hk-*` entries are declared in
`modules/home/git.nix`, `hk.pkl` runs nixfmt, statix, deadnix and shellcheck
before commit and `mise run check` before push, `programs.git.hooks` and
`hooks/pre-push` are gone, and a repository without `hk.pkl` runs nothing.

Changed by [#54](https://github.com/ranokay/dotfiles/issues/54): `hk` comes
from `packages/hk.nix`, a pinned release
([ADR 0016](0016-pinned-release-binaries.md)), because 2.15 serves its schema
from the binary (`amends "hk:/Config.pkl"`) and nixpkgs still ships 2.14. The
schema version no longer has to move with the binary. The five pre-commit
steps became one `treefmt` step in one `nix develop` call.

The entries run hk through `mise x`, as `hk install --global --mise` writes
them, so a repository's pinned linters resolve in shells that never activated
mise: ADR 0008 adds no mise shims to PATH. `hk` itself stays the Nix binary.
A repository whose `hk.pkl` has top-level `steps` but no `pre-commit` hook
gets hk's implicit one, which runs every step in fix mode; such a repository
sets `hooks { ["pre-commit"] { enabled = false } }` when commits should not
run its Gates (the Factory does, in
[ranokay/factory#332](https://github.com/ranokay/factory/pull/332)).

Changed by [#117](https://github.com/ranokay/dotfiles/pull/117): the entries
are every hook hk 2.16 installs globally (`commit-msg`, `pre-commit`,
`pre-push`, `prepare-commit-msg`), and put the profile on PATH as hk does.
They are [WA-009](../workarounds.md), and the `hk-hooks` check compares them
with what hk's `hk install --global --mise` writes.

Changed by [#112](https://github.com/ranokay/dotfiles/pull/112): `hk` returns
to nixpkgs now that it ships 2.16, so `packages/hk.nix` and WA-005 are gone.
