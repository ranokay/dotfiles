# Non-Apple launchd jobs on this machine that the flake cannot declare:
# app installers, out-of-tree services and manual tool exceptions own them.
# `mac doctor` accepts a job only when it is declared through
# `launchd.daemons`/`launchd.agents` in this repository or listed here, and
# expected.json carries this list as data. Add a label and a reason instead
# of letting doctor warn forever.
{
  "app.glaze.macos.main.cross-app-broker" = "Glaze app helper";
  "com.mikerosoft.threadbear.runner" = "Threadbear runner, a manual tool exception";
  "com.trycua.lume_daemon" = "Lume daemon, a manual tool exception";
  "dev.factory.gc" = "Factory maintenance job";
  "dev.factory.promotion-consolidate" = "Factory maintenance job";
  "dev.factory.secrets" = "Factory maintenance job";
  "dev.factory.verify-skill-maintenance" = "Factory maintenance job";
  "dev.kiri.daemon" = "Kiri Docker runtime daemon, a manual tool exception";
  "io.koito.lastfm-sync" = "Koito last.fm scrobbler";
  "org.chromium.keystone.agent" = "Chrome updater";
  "org.chromium.keystone.xpcservice" = "Chrome updater";
  "sh.atuin.daemon" = "Atuin background daemon; Home Manager wires the shell only";
  "com.google.keystone.agent" = "Google software update";
  "com.google.keystone.xpcservice" = "Google software update";
  "com.logi.optionsplus" = "Logi Options+ agent";
  "com.logitech.LogiRightSight.Agent" = "Logitech RightSight agent";
  "com.apphousekitchen.aldente-pro.helper" = "AlDente helper";
  "com.logi.optionsplus.updater" = "Logi Options+ updater";
  "com.tw93.MoleApp.systemhelper" = "Mole system helper";
  "com.windscribe.helper.macos" = "Windscribe VPN helper";
  "dev.orbstack.OrbStack.privhelper" = "OrbStack privileged helper";
  "systems.determinate.nix-daemon" = "Determinate Nix installer daemon";
  "systems.determinate.nix-installer.nix-hook" = "Determinate Nix installer hook";
  "systems.determinate.nix-store" = "Determinate Nix store daemon";
}
