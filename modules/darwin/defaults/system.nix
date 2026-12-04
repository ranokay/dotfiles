{ ... }:
{
  system.defaults = {
    NSGlobalDomain = {
      # Media keys by default; hold fn for F1–F12. The value is live after
      # activation; the key behavior applies at the next login.
      "com.apple.keyboard.fnState" = false;
      # Fast key repeat; holding a key repeats instead of opening the accent picker.
      KeyRepeat = 2;
      InitialKeyRepeat = 15;
      ApplePressAndHoldEnabled = false;
      AppleShowScrollBars = "WhenScrolling";
      AppleWindowTabbingMode = "always";
      AppleMeasurementUnits = "Centimeters";
      AppleMetricUnits = 1;
      AppleTemperatureUnit = "Celsius";
      NSDocumentSaveNewDocumentsToCloud = false;
      # Smart quotes, dashes, spelling and prediction live in
      # `modules/home/defaults.nix` so the same keys are never written twice.
    };

    trackpad = {
      Clicking = true;
      TrackpadRightClick = true;
      TrackpadThreeFingerDrag = true;
    };

    dock = {
      orientation = "bottom";
      autohide = true;
      tilesize = 48;
      magnification = false;
      minimize-to-application = true;
      show-recents = false;
      show-process-indicators = true;
      mru-spaces = false;
      scroll-to-open = false;
      static-only = true;
    };

    menuExtraClock = {
      Show24Hour = true;
      ShowSeconds = false;
      FlashDateSeparators = false;
    };

    finder = {
      AppleShowAllExtensions = true;
      AppleShowAllFiles = true;
      ShowPathbar = true;
      ShowStatusBar = true;
      ShowHardDrivesOnDesktop = false;
      ShowExternalHardDrivesOnDesktop = false;
      ShowRemovableMediaOnDesktop = false;
      ShowMountedServersOnDesktop = false;
      FXEnableExtensionChangeWarning = false;
      FXPreferredViewStyle = "Nlsv";
      FXDefaultSearchScope = "SCcf";
      FXRemoveOldTrashItems = true;
      NewWindowTarget = "Home";
      QuitMenuItem = true;
      _FXSortFoldersFirst = true;
      _FXShowPosixPathInTitle = true;
    };

    screencapture = {
      type = "png";
      target = "file";
      location = "~/Pictures/Screenshots";
      disable-shadow = true;
      show-thumbnail = false;
      include-date = true;
    };

    screensaver = {
      askForPassword = true;
      askForPasswordDelay = 0;
    };

    loginwindow = {
      GuestEnabled = false;
      DisableConsoleAccess = true;
    };

    CustomSystemPreferences."com.apple.SoftwareUpdate".AutomaticCheckForUpdates = true;

    # macOS updates are applied deliberately, not overnight.
    SoftwareUpdate.AutomaticallyInstallMacOSUpdates = false;

    WindowManager = {
      GloballyEnabled = false;
      AutoHide = false;
      StandardHideDesktopIcons = false;
      StageManagerHideWidgets = false;
      # A wallpaper click is not a button; showing the desktop is deliberate,
      # not an accidental click on the background. WindowManager applies it at
      # login, or after `killall WindowManager`.
      EnableStandardClickToShowDesktop = false;
    };

    desktopservices = {
      DSDontWriteNetworkStores = true;
      DSDontWriteUSBStores = true;
    };

    controlcenter.BatteryShowPercentage = true;
  };

  networking.applicationFirewall = {
    enable = true;
    blockAllIncoming = false;
    enableStealthMode = true;
    allowSigned = true;
  };
}
