{ ... }:
{
  programs.nix-plist-manager = {
    enable = true;
    options.applications.systemSettings = {
      general.softwareUpdate = {
        automaticallyDownloadNewUpdatesWhenAvailable = true;
        automaticallyInstallSystemDataFilesAndSecurityUpdates = true;
        automaticallyInstallApplicationUpdatesFromTheAppStore = true;
      };
      privacyAndSecurity.analyticsAndImprovements = {
        shareMacAnalytics = false;
        shareWithAppDevelopers = false;
      };
    };
  };
}
