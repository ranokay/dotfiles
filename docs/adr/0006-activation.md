# Activation is interactive and root

Status: Accepted

## Context

nix-darwin activation must run as root. The old `scripts/mac.sh` called
`darwin-rebuild` without `sudo` and failed, and the nightly launchd job ran as
the user, so it could not activate either.

## Decision

The only activation path is an interactive `sudo darwin-rebuild switch` through
`mac apply` and `mac rollback`, authenticated by Touch ID. No launchd or other
background job activates the system. `mac apply` and `mac update` exit 0 after
a successful activation and 2 on failure; doctor findings are printed but do
not change that exit code. `mac doctor` itself keeps 0 clean and 1 findings.

## Alternatives considered

- **A root nightly activation job.** It would build internet-fetched code
  unattended; see [ADR 0005](0005-updates.md) for why updates are CI-only, and
  it would put a root launchd context on a machine that does not have one.
- **A user-level launchd job.** It cannot pass the root check; the current job
  has never succeeded.
- **Skipping `sudo`.** Activation refuses to run.
- **Activating from CI.** CI cannot touch the machine.

## Consequences

Built ([#5](https://github.com/ranokay/dotfiles/issues/5)): `mac apply`,
`mac update` and `mac rollback` invoke `sudo` (Touch ID), apply and update
exit 0 after activation with doctor findings printed, and the launchd
`agents-update` job and `mac agents sync` are gone.

Changed by [#55](https://github.com/ranokay/dotfiles/issues/55): `mac apply`
no longer calls `darwin-rebuild switch`, which evaluates the flake a second
time. It builds the closure, lists that closure's Homebrew removals, then
does what `switch` does after its build: `sudo nix-env -p
/nix/var/nix/profiles/system --set <closure>` and `sudo <closure>/activate`.
The activated system is always the one whose removals were shown.
`mac rollback` still uses `darwin-rebuild --rollback`.
