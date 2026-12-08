{ ... }:
{
  system.defaults = {
    NSGlobalDomain = {
      # Media keys by default; hold fn for F1–F12. The value is live after
      # activation; the key behavior applies at the next login.
      "com.apple.keyboard.fnState" = false;
      # Fast key repeat, for moving through text and holding a key in vim.
      KeyRepeat = 2;
      # The shortest delay the Keyboard pane offers before a held key repeats.
      InitialKeyRepeat = 15;
      # Holding a key repeats it instead of opening the accent picker.
      ApplePressAndHoldEnabled = false;
      # Scroll bars appear only while scrolling, even with a mouse attached,
      # so they never take width from the content.
      AppleShowScrollBars = "WhenScrolling";
      # A new document opens as a tab of the window in front, not as one more
      # window to arrange.
      AppleWindowTabbingMode = "always";
      # Rulers and sizes in centimetres, whatever the region format chooses.
      AppleMeasurementUnits = "Centimeters";
      # Metric in every app that asks, whatever the region format chooses.
      AppleMetricUnits = 1;
      # Temperatures in Celsius, whatever the region format chooses.
      AppleTemperatureUnit = "Celsius";
      # New documents save to the Mac, where git, backups and the terminal see
      # them; iCloud Drive stays a deliberate choice in the save sheet.
      NSDocumentSaveNewDocumentsToCloud = false;
      # Smart quotes, dashes, spelling and prediction live in
      # `modules/home/defaults.nix` so the same keys are never written twice.
    };

    # The trackpad works without pressing down: a tap clicks, two fingers
    # right-click, and three fingers drag windows and selections.
    trackpad = {
      Clicking = true;
      TrackpadRightClick = true;
      TrackpadThreeFingerDrag = true;
    };

    dock = {
      # macOS's default edge, pinned so a Dock moved by hand shows as drift.
      orientation = "bottom";
      # Hidden until the pointer reaches it, so windows get the full height.
      autohide = true;
      # Small enough that the running apps fit in one row on the laptop screen.
      tilesize = 48;
      # Icons stay still under the pointer; at this size they are readable.
      magnification = false;
      # A minimized window goes into its app's icon, so the Dock doesn't grow.
      minimize-to-application = true;
      # Recent apps would add icons for apps that are not running.
      show-recents = false;
      # The dot under an icon is what marks an app as running.
      show-process-indicators = true;
      # Spaces keep their order instead of moving by most recent use, so each
      # one stays where it is expected.
      mru-spaces = false;
      # A scroll over an icon would open that app's windows by accident.
      scroll-to-open = false;
      # The Dock shows only running apps, as a switcher; Raycast launches the
      # rest.
      static-only = true;
    };

    menuExtraClock = {
      # 24-hour time, which never needs AM or PM to read.
      Show24Hour = true;
      # Seconds would redraw the menu bar every second for nothing.
      ShowSeconds = false;
      # The separators stay still rather than blinking every second.
      FlashDateSeparators = false;
    };

    finder = {
      # Every file shows its real extension, so `invoice.pdf.app` can't pass
      # for a PDF.
      AppleShowAllExtensions = true;
      # Dotfiles are shown: this Mac is configured through them.
      AppleShowAllFiles = true;
      # The folder's path at the bottom of the window, each part clickable.
      ShowPathbar = true;
      # The item count and free space at the bottom of the window.
      ShowStatusBar = true;
      # Drives stay in the sidebar; the desktop holds no icons.
      ShowHardDrivesOnDesktop = false;
      # Drives stay in the sidebar; the desktop holds no icons.
      ShowExternalHardDrivesOnDesktop = false;
      # Drives stay in the sidebar; the desktop holds no icons.
      ShowRemovableMediaOnDesktop = false;
      # Servers stay in the sidebar; the desktop holds no icons.
      ShowMountedServersOnDesktop = false;
      # Changing an extension is deliberate, so no dialog asks to confirm it.
      FXEnableExtensionChangeWarning = false;
      # List view: name, date and size in columns that sort.
      FXPreferredViewStyle = "Nlsv";
      # A search starts in the folder on screen, not the whole Mac.
      FXDefaultSearchScope = "SCcf";
      # The Trash empties itself after 30 days, so it never needs emptying.
      FXRemoveOldTrashItems = true;
      # A new window opens at home rather than Recents.
      NewWindowTarget = "Home";
      # Finder quits with ⌘Q like any app, which also restarts it after a
      # changed default.
      QuitMenuItem = true;
      # Folders come before files, as in an editor's file tree.
      _FXSortFoldersFirst = true;
      # The title shows the full path, ready to type in a terminal.
      _FXShowPosixPathInTitle = true;
    };

    screencapture = {
      # PNG keeps text and UI sharp, and is macOS's default, pinned.
      type = "png";
      # A capture becomes a file to attach, not something on the clipboard.
      target = "file";
      # One folder for every capture, so they never pile up on the desktop.
      location = "~/Pictures/Screenshots";
      # A window capture is the window alone, without the shadow's padding.
      disable-shadow = true;
      # No floating thumbnail: with it, the file is written only after the
      # thumbnail goes away.
      show-thumbnail = false;
      # The date and time in each name keeps captures in order and unique.
      include-date = true;
    };

    screensaver = {
      # The screen saver and sleep lock the Mac; Touch ID or the password
      # opens it again.
      askForPassword = true;
      # Locked at once, with no grace period for someone at an unattended Mac.
      askForPasswordDelay = 0;
    };

    loginwindow = {
      # One person uses this Mac; a guest account would be a way in without
      # FileVault's password.
      GuestEnabled = false;
      # `>console` at the login window can't skip the GUI's sign-in.
      DisableConsoleAccess = true;
    };

    # Stage Manager stays off, so windows stay where they are put. Its other
    # keys are pinned so that turning it on shows desktop icons, widgets and
    # the recent-apps strip as macOS does by default.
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

    # No .DS_Store on shares and USB drives, where it shows up as clutter on
    # other systems and in other people's folders.
    desktopservices = {
      DSDontWriteNetworkStores = true;
      DSDontWriteUSBStores = true;
    };

    # The percentage says how long the battery lasts; the icon alone doesn't.
    controlcenter.BatteryShowPercentage = true;
  };

  networking.applicationFirewall = {
    # An app must be allowed before it accepts incoming connections.
    enable = true;
    # Not every connection: Tailscale, RustDesk and sharing still accept
    # them.
    blockAllIncoming = false;
    # The Mac doesn't answer pings or probes on closed ports, so it is
    # quieter on a café or hotel network.
    enableStealthMode = true;
    # Signed software accepts connections without a prompt for each app.
    allowSigned = true;
  };
}
