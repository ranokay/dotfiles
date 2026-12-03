# Activation is interactive and root

Status: Accepted

## Context

nix-darwin activation must run as root. `scripts/mac.sh` calls
`darwin-rebuild` without `sudo` and fails, and the nightly launchd job runs as
the user, so it cannot activate either.

## Decision

The only activation path is an interactive `sudo darwin-rebuild switch` through
`mac apply` and `mac rollback`, authenticated by Touch ID. No launchd or other
background job activates the system. `mac apply` and `mac update` exit 0 after
a successful activation and 2 on failure; doctor findings are printed but do
not change that exit code. `mac doctor` itself keeps 0 clean, 1 findings, 2
error.

## Alternatives considered

- **A root nightly activation job.** It would build internet-fetched code
  unattended; see [ADR 0005](0005-updates.md) for why updates are CI-only, and
  it would put a root launchd context on a machine that does not have one.
- **A user-level launchd job.** It cannot pass the root check; the current job
  has never succeeded.
- **Skipping `sudo`.** Activation refuses to run.
- **Activating from CI.** CI cannot touch the machine.

## Consequences

Not built yet: [#5](https://github.com/ranokay/dotfiles/issues/5) makes `mac apply` and `mac rollback` invoke `sudo`, fixes the
exit codes, and deletes `launchd.agents.agents-update` along with
`mac agents sync`. Until then activation fails as described in [#5](https://github.com/ranokay/dotfiles/issues/5).
