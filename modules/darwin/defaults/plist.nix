{ ... }:
{
  programs.nix-plist-manager = {
    enable = true;
    options.applications.systemSettings = {
      # The whole Software Update pane lives here. macOS checks for updates on
      # its own; the pane has no check toggle to set.
      general.softwareUpdate = {
        automaticallyDownloadNewUpdatesWhenAvailable = true;
        # macOS updates are applied deliberately, not overnight.
        automaticallyInstallMacOSUpdates = false;
        automaticallyInstallSystemDataFilesAndSecurityUpdates = true;
        automaticallyInstallApplicationUpdatesFromTheAppStore = true;
      };
      # No crash or usage data leaves the Mac, for Apple or for app developers.
      privacyAndSecurity.analyticsAndImprovements = {
        shareMacAnalytics = false;
        shareWithAppDevelopers = false;
      };
    };
  };
}
