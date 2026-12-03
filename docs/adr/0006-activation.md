# Activation is interactive and root

Status: Accepted

## Context

nix-darwin activation must run as root. `scripts/mac.sh` calls
`darwin-rebuild` without `sudo` and fails, and the nightly launchd job runs as
the user, so it cannot activate either.

## Decision

The only activation path is an interactive `sudo darwin-rebuild switch` through
`mac apply` and `mac rollback`, authenticated by Touch ID. No launchd or other
background job activates the system. `mac apply` and `mac update` exit 0 on
success and print doctor findings without propagating their exit code.

## Alternatives considered

- **A root nightly activation job.** It builds internet-fetched code
  unattended every night, and a successful run would dirty `flake.lock` and
  block the next ([ADR 0005](0005-updates.md)).
- **A user-level launchd job.** It cannot pass the root check; the current job
  has never succeeded.
- **Skipping `sudo`.** Activation refuses to run.
- **Activating from CI.** CI cannot touch the machine.

## Consequences

Not built yet: #5 makes `mac apply` and `mac rollback` invoke `sudo`, fixes the
exit codes, and deletes `launchd.agents.agents-update` along with
`mac agents sync`. Until then activation fails as described in #5.
