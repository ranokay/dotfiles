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
        appearance = "Dark";
        accentColor = "Multicolor";
        sidebarIconSize = "Medium";
      };

      keyboard = {
        # On by choice: keyboard navigation is worth the focus ring macOS
        # draws on a dialog's first button before any key is pressed.
        keyboardNavigation = true;
        textInput = {
          addPeriodWithDoubleSpace = false;
          capitalizeWordsAutomatically = false;
          correctSpellingAutomatically = false;
          showInlinePredictiveText = false;
          showSuggestedReplies = false;
          useSmartQuotesAndDashes = false;
        };
      };

      appleIntelligenceAndSiri.siri.enable = false;
      menuBar.siri = false;
      privacyAndSecurity.appleAdvertising.personalizedAds = false;

      desktopAndDock.windows.closeWindowsWhenQuittingAnApplication = true;
    };
  };
}
