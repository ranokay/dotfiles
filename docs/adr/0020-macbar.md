# macbar: a Rune menu bar app and map that reads `mac --json`

Status: Accepted. Supersedes [ADR 0014](0014-gui-deferred.md). Amended by
[ADR 0022](0022-macbar-preferences.md)

## Context

[ADR 0014](0014-gui-deferred.md) deferred the GUI until its requirements were
known and left the framework open between GPUI and Rune. They are known now:

- an always-visible signal of whether the Mac matches `main` and whether
  anything needs attention;
- a visual map of everything the configuration declares, so finding an app,
  a setting or the reason it is set does not mean reading Nix files.

The CLI contract ([docs/json.md](../json.md)) covers status, diff and doctor.
It does not say which commit is running, which update PRs are waiting, or what
the configuration declares.

## Decision

macbar is its own repository, `ranokay/macbar`, built with Rune. ADR 0014's
rule carries over: it is a read-only client of `mac … --json` and never writes
defaults, packages or configuration, except its own preferences file in the
checkout ([ADR 0022](0022-macbar-preferences.md)). To change something, you
edit the file that declares it.

One app has two parts.

**The menu bar item (v0.1).** An accessory app with no Dock icon. Its icon has
four states:

- **problem:** a doctor `fail`: breakage, low disk among it (v0.3; before,
  any `warn` too, and macbar's own 20 GiB threshold);
- **something to do:** a doctor `warn` (drift or clutter), commits not yet
  applied, a checkout behind GitHub's main, or a green update PR;
- **can't tell:** a `mac` command failed, or a doctor row is `unknown`;
- **all clear.**

A native menu, which macOS draws, lists the signals and offers Apply…, Pull
and apply… (`mac apply --pull`, enabled while the checkout is behind), Show
diff… and Run doctor…. Each opens a Warp Tab Config that runs the command in a
terminal, so Touch ID, the removal list and the confirmation stay in the CLI.
Local signals refresh every 15 minutes, on wake, when `/run/current-system`
changes and when the checkout's HEAD moves. `mac updates` refreshes every 30
minutes, and opening the menu never waits. A notification fires once for each
doctor row that starts failing, and clicking it opens the Map. These intervals,
the notifications, the actions and the editor are settings the dotfiles
declare; [ADR 0022](0022-macbar-preferences.md) amends how macbar's Settings
window edits its preferences (see Consequences).

**The Map window (v0.2).** A Rune window with five sections: Status, Apps and
tools by source, macOS settings by area, Agents and MCP servers, and Services.
A bar of counts per source sits above a sidebar, a list, a detail pane and one
search across everything. Each item shows its value or version, its source,
its description, the comment that says why it is set, any doctor finding, and
"Open in VS Code" at the file that declares it. The Map shows what the
configuration declares; apps on the Mac that nothing declares are later work.

The CLI gains each fact first, so the terminal sees everything macbar sees:

- `mac status --json` reports the running commit and how far HEAD is ahead of
  it ([#81](https://github.com/ranokay/dotfiles/issues/81)).
- `mac updates --json` reports open update PRs and how far GitHub's `main` is
  ahead, without fetching
  ([#82](https://github.com/ranokay/dotfiles/issues/82)).
- `mac inventory --json` prints `~/.config/mac/inventory.json`, which Home
  Manager generates at build time with each item's source, declaring file,
  description and, for settings, the why comment. A flake check fails when a
  setting has no comment
  ([#83](https://github.com/ranokay/dotfiles/issues/83)).

Shipping follows [ADR 0016](0016-pinned-release-binaries.md). macbar's CI
builds an ad-hoc-signed `Macbar.app` on a macOS runner and attaches the zip to
a GitHub release. `packages/macbar.nix` pins it, the daily update workflow
moves the pin, and a Home Manager launchd agent runs the app from the store.
The agent restarts it only after a crash, so Quit lasts until the next login
([#84](https://github.com/ranokay/dotfiles/issues/84)). The agent runs the
bundle's executable directly, with no shell wrapper, so macOS attributes its
file access to Macbar rather than to bash; macbar's own `--log` keeps the last
run's output in `macbar.log.1`. The release workflow also attests the zip's
build provenance, and the bump verifies that attestation: a release asset
uploaded by hand, even by someone with write access, does not move the pin. In macbar, a weekly
workflow moves Rune's pinned `dev` revision through the update App, gated by
macbar's own `check`.

Agents verify the Map with Rune's headless renders of fixture inventories.
Rune does not draw the menu, so the menu gets unit tests of its model, built
from the `docs/json.md` fixtures, plus one screenshot of the real menu.

## Alternatives considered

- **GPUI.** It has no menu bar item: GPUI never creates an `NSStatusItem`.
- **SwiftUI.** `MenuBarExtra` is the most mature menu bar API and would make
  the smaller app. Rune was chosen to try it: the Map uses its renderer, and
  its headless mode lets agents check the Map without a screen. SwiftUI is the
  fallback if Rune's menu bar API (added in December 2026) or its
  notifications fail, or if the pinned `dev` revision stops building.
- **A custom panel under the icon instead of a native menu.** More to build
  and test for something read at a glance. The Map window carries the detail.
- **Building macbar inside this flake.** Every change would compile on the
  Mac, which the build budget forbids ([ADR 0011](0011-build-time.md)).
- **Evaluating the checkout when the Map opens.** 10–30 seconds per opening,
  and it shows unapplied edits, which "not applied" and `mac diff` already
  cover.
- **Developer ID signing and notarization.** A yearly fee, and Gatekeeper
  only checks downloads it quarantines. A Nix fetch is not one.
- **A Login Item that the app registers itself.** That is state outside the
  configuration; the launchd agent is declared.
- **Settings macbar stores itself**, in its defaults or a file in Application
  Support. That is state outside the configuration too, and the Map would show
  values nothing declares. [ADR 0022](0022-macbar-preferences.md) allows its
  Settings window to write only a preferences file in the checkout.
- **Terminal.app for the actions.** It needs no configuration but is not the
  terminal in use. Warp cannot run a command from a URL, so Tab Configs carry
  the commands. [ADR 0022](0022-macbar-preferences.md) adds Terminal as a
  second choice, with `.command` scripts.

## Consequences

Built: [#81](https://github.com/ranokay/dotfiles/issues/81),
[#82](https://github.com/ranokay/dotfiles/issues/82),
[#83](https://github.com/ranokay/dotfiles/issues/83), macbar v0.1, the Map
window in v0.2 ([ranokay/macbar#5](https://github.com/ranokay/macbar/issues/5))
and, by [#84](https://github.com/ranokay/dotfiles/issues/84), its install:
`packages/macbar.nix` pins a published release, which the daily update moves (`scripts/bump-release.sh`), and `modules/home/macbar.nix` declares the
launchd agent and the Warp Tab Configs `mac_apply`, `mac_diff`,
`mac_doctor` and `mac_pull`. The agent sets `PATH` to the Nix profiles ahead of the OS
directories, because launchd's own `PATH` has no `mac`; a `code` launcher in
the Home Manager profile is for shells, and [ADR 0022](0022-macbar-preferences.md)
has the Map open a declaring file through `/usr/bin/open`. v0.1
settled its three risks on this Mac: Rune's menu bar API works, the
notification grant survives a new ad-hoc signature and a new store path, and a
bundle in the Nix store verifies and runs.

The weekly Rune bump
([ranokay/macbar#4](https://github.com/ranokay/macbar/issues/4)) is built too:
it opens its rolling PR once the update App's client ID and private key are
set on ranokay/macbar as `UPDATE_APP_CLIENT_ID` and `UPDATE_APP_PRIVATE_KEY`,
and fails naming them until then. ranokay approved release tags in advance, so
a merged version bump is tagged without a separate ask.

macbar v0.5 reads its settings from a JSON file that `modules/home/macbar.nix`
declares and the agent passes as `--settings`: the check intervals, which
transitions notify and what clicking one opens, the terminal actions and the
editor, and the icon style. Its Settings window shows them read-only, and
Edit… opens that file, so changing one is an edit and `mac apply`. An action
is either `open` with a URL or `run` with a program and its arguments, so a
terminal other than Warp needs a settings change, not a macbar release. The
`macbar-settings` flake check runs the agent's own macbar with
`--check-settings` on the agent's own file, so a value macbar would refuse
fails the gate rather than the agent.

That read-only window and the edit-and-`mac apply` step it required were
amended by [ADR 0022](0022-macbar-preferences.md): the generated file is now
the declared settings (the preferences path, terminals and editors), and the
preferences it names live in `modules/home/macbar.json` in the checkout,
edited by the Settings window and read live. The `macbar-settings` check
still runs macbar's `--check-settings` on the declared settings and the
checkout's preferences.
