# Per-user settings that `system.defaults` cannot type. This module must never
# write a key that `modules/darwin/defaults/system.nix` also writes:
#   - appearance.*        -> com.apple.interfaceStyle and accent colours
#   - keyboard.textInput  -> NSAutomatic* (smart quotes, spelling, prediction)
#   - keyboard.keyboardNavigation -> AppleKeyboardUIMode
# Key repeat stays in `system.nix` (KeyRepeat / InitialKeyRepeat).
{ ... }:
{
  programs.nix-plist-manager = {
    enable = true;
    options.applications.systemSettings = {
      appearance = {
        # Dark, to match the terminal and the editors.
        appearance = "Dark";
        # Each app's own accent colour, macOS's default, pinned so a change
        # made in System Settings shows as drift.
        accentColor = "Multicolor";
        # macOS's default size, pinned the same way.
        sidebarIconSize = "Medium";
      };

      keyboard = {
        # On by choice: keyboard navigation is worth the focus ring macOS
        # draws on a dialog's first button before any key is pressed.
        keyboardNavigation = true;
        # Text goes in as typed. Autocorrect, auto-capitals, smart quotes and
        # predictions rewrite code, commands and Markdown typed into any app.
        textInput = {
          addPeriodWithDoubleSpace = false;
          capitalizeWordsAutomatically = false;
          correctSpellingAutomatically = false;
          showInlinePredictiveText = false;
          showSuggestedReplies = false;
          useSmartQuotesAndDashes = false;
        };
      };

      # Siri goes unused, so it neither listens nor sends requests to Apple.
      appleIntelligenceAndSiri.siri.enable = false;
      # No menu bar item for Siri, which is off.
      menuBar.siri = false;
      # Apple's own ads don't use what it knows about this account.
      privacyAndSecurity.appleAdvertising.personalizedAds = false;

      # An app reopens clean instead of restoring every window it had.
      desktopAndDock.windows.closeWindowsWhenQuittingAnApplication = true;
    };
  };
}
