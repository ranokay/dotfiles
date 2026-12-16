# macbar's preferences are a file in the checkout its Settings window writes

Status: Accepted. Amends [ADR 0020](0020-macbar.md).

## Context

macbar v0.5 read its settings from a JSON file that `modules/home/macbar.nix`
generated and the launchd agent passed as `--settings`: the check intervals,
which transitions notify and what clicking one opens, the terminal actions
and the editor, and the icon style. Its Settings window showed them read-only,
and changing one took an edit in Nix and `mac apply`. The user asked to change
macbar's settings in macbar.

## Decision

Nix still declares which terminals and editors exist and how each starts, in
the `--settings` file `modules/home/macbar.nix` generates. The preferences
themselves are one JSON file, `modules/home/macbar.json`, in the checkout.
Its format and values are in macbar's `docs/settings.md`. This is one
exception to ADR 0020's rule that macbar never writes configuration.

- The declared settings name the preferences file (`preferences`), the
  terminals (`Warp` with Tab Configs, and `Terminal` with one generated
  `.command` script per action) and the editors (`VS Code` and `Zed`),
  started through `/usr/bin/open` so they read the login shell's environment
  rather than launchd's.
- macbar writes `modules/home/macbar.json` and no other file, only when a
  setting changes in its Settings window. A change takes effect at once. An
  edit by hand, a pull and a branch switch do too: macbar rereads the file
  when it changes.
- macbar never commits the file. It waits in the checkout for the next
  dotfiles commit.
- The closure does not depend on the contents of `modules/home/macbar.json`.
  Only the declared settings are built, so changing a preference needs no
  build and no `mac apply`.
- The `macbar-settings` flake check runs the agent's own macbar with
  `--check-settings` on the declared settings and `--checkout` on a source
  tree holding `modules/home/macbar.json`, so a value macbar would refuse
  fails the gate.
- `mac apply --pull` tolerates a locally changed `modules/home/macbar.json`.
  Git's own fast-forward still refuses when an incoming commit changes the
  same file, and every other uncommitted tracked change still refuses before
  the pull.

## Alternatives considered

- **The app's defaults or a file in Application Support.** That is state
  outside the configuration, lost on a restore, and the Map would show values
  nothing declares.
- **macbar committing the change or opening a PR.** The app would need git
  credentials and network access, and every settings change would become a
  commit or a PR. A local file lets the change wait for the user's next
  dotfiles commit.
- **macbar editing `modules/home/macbar.nix`.** Changing one value in Nix code
  without touching the rest of it is fragile, and the change would still need
  a build and `mac apply`.
- **Keeping the settings read-only.** Changing a preference would still take
  an edit and `mac apply`, which the window was meant to remove.

## Consequences

A change made in the Settings window leaves `modules/home/macbar.json` as an
uncommitted file in the checkout. `mac status` counts it under
`repo N uncommitted file(s)`, and the next dotfiles commit records it.
`mac apply --pull` tolerates that file unless an incoming commit changes it
too. macbar reads the file from the checkout, so a checkout on another branch
changes the live values. When the file is missing or invalid, macbar keeps
the last values it read, or the defaults at start, names the problem in the
Settings window and disables the form there, so an edit never replaces a file
it could not read.

The reasons for the current preferences: `icon` is `template` so the glyph is
monochrome like the rest of the menu bar and turns red only on a problem.
`checks.mac_minutes` is 15 because wake, a new HEAD and a new generation
already check at once, so the timer only catches drift nothing announced.
`checks.github_minutes` is 30 because `mac updates` asks GitHub and update
PRs open at most daily. `notify.doctor_fails` is on because a failing doctor
row is the one state worth interrupting for. `notify.doctor_warns` is off
because warnings already turn the icon to "something to do".
`notify.update_passing` is off because the daily `llm-agents` PR merges
itself once it passes, so it would post every day for nothing to do.
`notify.login_waiting` is on because `mac apply` asks for the logout only in
its terminal, which is easy to close and forget. `click_opens` is `map`
because the Map lists the failing rows first, each with its finding. Quiet
hours are disabled because only failures notify, and they should not wait for
the morning. `terminal` is Warp, the terminal in use; `editor` is VS Code,
the editor in use.
