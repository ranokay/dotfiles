# flake.lock changes only through CI update PRs

Status: Accepted

## Context

Three things changed `flake.lock`: a nightly launchd job that has never
succeeded, `mac update`, and a Renovate PR that also manages the flake.
Nothing checked how much an update would compile locally before it landed.
GitHub also does not start workflows for a pull request opened with the
default `GITHUB_TOKEN`, so an updater that used it would open PRs that never
run `check`. The default-branch ruleset requires signed commits, so an update
commit pushed unsigned from a runner can never merge.

## Decision

`flake.lock`'s automated path is two scheduled workflows.
`.github/workflows/update-llm-agents.yml` runs daily and moves only the
`llm-agents` input together with the pinned mise, Periphery Pro, macbar and
Thymer releases ([ADR 0016](0016-pinned-release-binaries.md)).
`.github/workflows/update-flake-inputs.yml` runs weekly and moves every other
root input in one PR; the input list is read from `flake.lock`, so a new input
is covered without editing the workflow. Both use
`peter-evans/create-pull-request`, pinned by commit, request only
`contents: read` (the App token carries the writes), and have
`workflow_dispatch`.
Each PR runs `check`, so the full darwin closure builds on GitHub's macOS
runner before merge ([#6](https://github.com/ranokay/dotfiles/issues/6)).

The update PRs are authored by the update GitHub App: a private App owned by
ranokay, installed only on this repository, with Contents and Pull requests
write. Its client ID is the `UPDATE_APP_CLIENT_ID` repository variable and its
private key the `UPDATE_APP_PRIVATE_KEY` secret. Each run mints a one-hour
installation token with `actions/create-github-app-token`, pinned by commit and
limited to `contents: write` and `pull-requests: write`, and
`create-pull-request` uses it with `sign-commits: true`. The action then commits
through the API and GitHub signs the commit as the App's bot, which the
ruleset's signed-commit rule needs; a PR an App token opens still starts
`check`. The workflows fail with an error naming the missing variable or
secret, and never fall back to `GITHUB_TOKEN` to author the PR. The daily workflow does pass `github.token`
to the Periphery bump as an environment variable, only to lift GitHub's
anonymous API rate limit; `contents: read` is its whole permission and it
never reaches `create-pull-request`. The App's private key does not expire;
rotating it means generating a new key, setting the secret and deleting the old
key ([docs/runbook.md](../runbook.md)).

Each workflow keeps one PR. `create-pull-request` commits to a fixed branch and
force-pushes it on every run, rebased on `main`, so a newer release updates the
open PR instead of opening another. When `main` already holds the change, the
next run closes the PR and deletes its branch (`delete-branch: true`).

The default-branch ruleset requires the `check` status, so an update PR cannot
merge before the closure build passes. The daily PR enables auto-merge
(squash) with the App token, so it merges once `check` passes and its review
threads are resolved; merging changes no Mac until `mac apply`, which shows
the diff first. It carries llm-agents and the pinned mise, Periphery Pro,
macbar and Thymer releases, so a new pinned release reaches the Mac at the
next `mac apply` without a review. The weekly flake-inputs PR moves nixpkgs
and the taps, and stays merged by hand.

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
- **A fine-grained PAT.** This record's first choice, as the smaller setup.
  `create-pull-request` cannot sign a commit made with a PAT, so once the
  ruleset required signed commits every update PR was blocked
  ([#46](https://github.com/ranokay/dotfiles/pull/46)); the PAT also expired
  and needed rotating.
- **A `GITHUB_TOKEN` updater.** `sign-commits` signs its commits, but its PR
  starts no workflow: the job would need write permissions to dispatch `check`
  itself, or a person to close and reopen each PR, and AI Review would never
  run.
- **A signing key in Actions secrets.** Keeps the PAT, but stores a long-lived
  key that signs as ranokay in CI.

## Consequences

Built ([#6](https://github.com/ranokay/dotfiles/issues/6)): the two workflows,
the `GH_TOKEN_FOR_UPDATES` requirement, and the Actions-only Renovate config.
The default-branch ruleset that requires `check` is applied by ranokay after
the PR merges, because repository settings need `repo-settings.py --apply` or
`gh api`; update PRs were merged by hand until the daily one began to merge
itself. [`mac update`](../../mise-tasks/mac/update)
still runs `nix flake update` and activation only; it never commits or pushes.
[#5](https://github.com/ranokay/dotfiles/issues/5) removed the nightly launchd
`agents-update` job, so nothing on the Mac updates or activates unattended.
[#61](https://github.com/ranokay/dotfiles/issues/61) pinned the Factory
actions by digest and moved the `determinate` input to FlakeHub's 3.x
releases, so the daily update follows Determinate's releases, not its `main`
branch. Changed by [#77](https://github.com/ranokay/dotfiles/issues/77): the
update GitHub App replaced the `GH_TOKEN_FOR_UPDATES` PAT, so update commits are
signed and can merge under the signed-commit rule. Changed by
[#112](https://github.com/ranokay/dotfiles/pull/112): `hk` is no longer pinned,
so the daily update carries the pinned mise, Periphery Pro, macbar and Thymer
releases.
