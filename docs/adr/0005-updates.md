# flake.lock changes only through CI update PRs

Status: Accepted

## Context

Three things changed `flake.lock`: a nightly launchd job that has never
succeeded, `mac update`, and a Renovate PR that also manages the flake.
Nothing checked how much an update would compile locally before it landed.

## Decision

`flake.lock` changes only through scheduled CI PRs: `llm-agents` daily, every
other input weekly in one PR. Each PR runs the existing `check` workflow, so
the full darwin closure builds on GitHub's macOS runner before merge. Renovate
is scoped to GitHub Actions only, pinned by digest. Nothing updates or
activates unattended on the Mac. `mac update` remains the manual
update-and-build path and never commits or pushes.

## Alternatives considered

- **A nightly local update job.** It never succeeded, a successful run would
  dirty `flake.lock` and block the next, and it builds internet-fetched code
  unattended ([#5](https://github.com/ranokay/dotfiles/issues/5) removes it).
- **Renovate managing the flake.** No local build budget, and dependency
  policy mixed with Actions pinning.
- **Manual updates as the only path.** Easy to skip, with no closure build
  before merge.
- **Dependabot instead.** Same missing build budget.

## Consequences

Not built yet: [#6](https://github.com/ranokay/dotfiles/issues/6) adds the two update workflows, scopes Renovate and adds the
local build budget check. Today the nightly launchd `agents-update` job still
tries to bump `llm-agents` locally, and [#5](https://github.com/ranokay/dotfiles/issues/5) removes it. [#6](https://github.com/ranokay/dotfiles/issues/6) also aligns the local
Determinate Nix release with the version CI uses.
