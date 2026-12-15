# Apps installed by hand, by bundle name in /Applications or ~/Applications,
# each with why it stays outside Homebrew: no cask exists, the cask is pinned
# to a different build or disabled, or the app installs itself. `mac doctor`'s
# apps row accepts an app from a declared cask, the App Store, Apple or this
# list, warns on any other, and warns on a name here that is not installed.
{
  "Air Live Drive" = "No cask.";
  Ardia = "The cask ships the stable build; this is the nightly.";
  BetterAudio = "The cask ships the stable build; this is the beta.";
  Bounce = "No cask.";
  "Claude Code URL Handler" = "Installed by the Claude Code CLI into ~/Applications.";
  Codenotch = "No cask.";
  Droppy = "The cask ships the stable build; this is the nightly.";
  "Droppy Playground" = "No cask.";
  Factory = "The Factory agent host's installer.";
  FedoraMediaWriter = "The pinned fedora-media-writer cask is disabled because it fails Gatekeeper.";
  "Found'er" = "No cask.";
  Glance = "The pinned glance-chamburr cask is disabled because it fails Gatekeeper.";
  "IDA Free 9.3" = "No cask.";
  Kiri = "No cask.";
  PrefEdit = "No cask.";
  "Qt Maintenance Tool" = "No cask; it is the installer wrapper, not the Qt SDK.";
  "Screen Studio" = "The cask ships a different major build.";
  "T3 Code (Nightly)" =
    "The running agent host; kept out of Homebrew so no install, upgrade or cleanup can touch it.";
  Thymer = "No cask.";
  VeraVox = "No cask.";
  WallBe = "No cask.";
  WheelClick = "No cask.";
}
