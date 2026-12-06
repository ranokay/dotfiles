# flake.lock changes only through CI update PRs

Status: Accepted

## Context

Three things changed `flake.lock`: a nightly launchd job that has never
succeeded, `mac update`, and a Renovate PR that also manages the flake.
Nothing checked how much an update would compile locally before it landed.
GitHub also does not start workflows for a pull request opened with the
default `GITHUB_TOKEN`, so an updater that used it would open PRs that never
run `check`.

## Decision

`flake.lock`'s automated path is two scheduled workflows.
`.github/workflows/update-llm-agents.yml` runs daily and moves only the
`llm-agents` input together with the pinned mise and Periphery Pro releases
([ADR 0016](0016-pinned-release-binaries.md)).
`.github/workflows/update-flake-inputs.yml` runs weekly and moves every other
root input in one PR; the input list is read from `flake.lock`, so a new input
is covered without editing the workflow. Both use
`peter-evans/create-pull-request`, pinned by commit, request only
`contents: read` (the fine-grained PAT carries the writes), and have
`workflow_dispatch`.
Each PR runs `check`, so the full darwin closure builds on GitHub's macOS
runner before merge ([#6](https://github.com/ranokay/dotfiles/issues/6)).

The update PRs are authored by the `GH_TOKEN_FOR_UPDATES` fine-grained personal
access token, scoped to this repository with Contents and Pull requests write.
That is the token choice: a `GITHUB_TOKEN`-authored PR does not start `check`,
and closing and reopening it is a manual step a scheduled job cannot do. A
GitHub App token would also work, but needs an App, an installation and two
secrets; one fine-grained PAT is smaller. The workflows fail with an error
naming the secret when it is missing or rejected, and never fall back to
`GITHUB_TOKEN` to author the PR. The daily workflow does pass `github.token`
to the Periphery bump as an environment variable, only to lift GitHub's
anonymous API rate limit; `contents: read` is its whole permission and it
never reaches `create-pull-request`. A fine-grained PAT expires, so it is
rotated before its expiry date: create a new token and run
`gh secret set GH_TOKEN_FOR_UPDATES -R ranokay/dotfiles`, then delete the old
one ([docs/runbook.md](../runbook.md)).

The default-branch ruleset requires the `check` status, so an update PR cannot
merge before the closure build passes. The two updater PRs are merged by hand;
their workflows do not enable auto-merge.

Renovate is scoped to GitHub Actions only (`enabledManagers:
["github-actions"]`, `nix` disabled) and pins every action by digest with its
release tag in a comment, `ranokay/factory`'s included: a moved tag must not
change what runs here. It still extends
the Factory preset, so Renovate's own Actions PRs keep the preset's weekly
schedule, minor/patch grouping and platform auto-merge, now gated by the
required `check`. That is not a conflict with Actions-only: the only manager
left is `github-actions`, and the preset's mise and hk custom managers match
nothing here. Nothing updates or activates unattended on the Mac. `mac update`
remains the manual update-and-build path: it moves `flake.lock` in the working
tree, applies it, and never commits or pushes.

## Alternatives considered

- **A nightly local update job.** It never succeeded, a successful run would
  dirty `flake.lock` and block the next, and it builds internet-fetched code
  unattended ([#5](https://github.com/ranokay/dotfiles/issues/5) removes it).
- **Renovate managing the flake.** No local build budget, and dependency
  policy mixed with Actions pinning.
- **Manual updates as the only path.** Easy to skip, with no closure build
  before merge.
- **Dependabot instead.** Same missing build budget.
- **A `GITHUB_TOKEN` updater and closing and reopening each PR.** The action's
  own documented workaround; it turns a scheduled job back into a manual one.
- **A GitHub App token.** More setup than one fine-grained PAT for the same
  result; it stays the option if the PAT becomes a burden.

## Consequences

Built ([#6](https://github.com/ranokay/dotfiles/issues/6)): the two workflows,
the `GH_TOKEN_FOR_UPDATES` requirement, and the Actions-only Renovate config.
The default-branch ruleset that requires `check` is applied by ranokay after
the PR merges, because repository settings need `repo-settings.py --apply` or
`gh api`; update PRs are merged by hand. [`mac update`](../../mise-tasks/mac/update)
still runs `nix flake update` and activation only; it never commits or pushes.
[#5](https://github.com/ranokay/dotfiles/issues/5) removed the nightly launchd
`agents-update` job, so nothing on the Mac updates or activates unattended.
[#61](https://github.com/ranokay/dotfiles/issues/61) pinned the Factory
actions by digest and moved the `determinate` input to FlakeHub's 3.x
releases, so the daily update follows Determinate's releases, not its `main`
branch.
