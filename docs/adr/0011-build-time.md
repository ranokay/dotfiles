# No overlays, a build budget, and no binary cache yet

Status: Accepted

## Context

`nix flake check` builds the full darwin closure. After a full update, 36
derivations build locally: 35 are manuals, option docs and config, and the one
real compile is `jadx`. The `llm-agents` binary cache depends on its own
nixpkgs, so making it follow nixpkgs would compile agents from source.

## Decision

There are no overlays. An input whose cache depends on its own nixpkgs
(`llm-agents`) does not follow. CI fails an update that would compile anything
outside an allowlist of trivial config derivations and names each offender.
There is no binary cache until that check shows a recurring need; Cachix's
free public tier is the fallback. Documentation builds are off.

## Alternatives considered

- **A binary cache now.** No measured need, and it adds a service to maintain.
- **Overlays.** They break the one-nixpkgs rule.
- **`llm-agents` following nixpkgs.** Agents would rebuild on every nixpkgs
  move.
- **No build budget.** Updates compile silently and slowly.

## Consequences

Built: no overlays, and `llm-agents` without `follows`. Documentation builds
are off (nix-darwin `documentation.enable = false` and Home Manager's
manuals), `jadx` is gone and package man pages stay, all by
[#5](https://github.com/ranokay/dotfiles/issues/5). The nix-darwin
uninstaller is disabled as well: it embeds a fresh system whose manual is
rebuilt even with `documentation.enable` off, so it was the last source of
option-doc builds.

The budget is
[`scripts/build-budget.sh`](../../scripts/build-budget.sh) with its allowlist
in [`scripts/build-budget.allow`](../../scripts/build-budget.allow), run by
`scripts/check.sh` before `nix flake check`, so the closure is only
built once the dry-run names no offender
([#6](https://github.com/ranokay/dotfiles/issues/6)). CI, `mise run check` and
pre-push all run that script since
[#54](https://github.com/ranokay/dotfiles/issues/54). The allowlist is data
and every entry is a trivial config artifact. No binary cache is configured;
Cachix's free public tier remains the recorded fallback if the budget reports
a recurring compile.

The checks live in [`checks/`](../../checks/default.nix) since
[#59](https://github.com/ranokay/dotfiles/issues/59), and they use the host's
package set, so the flake has one nixpkgs instance and one unfree allowlist
(`hosts/mac`). A script check's source is the `lib.fileset` of the files it
reads, not the whole flake: editing a Markdown file changes only the
`formatting` check's derivation, and an unchanged check is not rebuilt. Pure
evaluation fixtures are eval tests (`tests/<name>/expr.nix` against
`expected.nix`) that fail while the flake evaluates.
