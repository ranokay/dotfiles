# Declared preferences macOS reads only when a login session starts, as
# "domain key" pairs of the defaults the expectations list. `mac apply`
# records the ones an activation changed, and `mac doctor`'s session row says
# to log out until the next login. A pair no defaults file declares fails
# evaluation, so the list cannot outlive its setting.
[
  # The event system loads the key repeat rate, its delay and the fn-key mode
  # when the session starts.
  "NSGlobalDomain KeyRepeat"
  "NSGlobalDomain InitialKeyRepeat"
  "NSGlobalDomain com.apple.keyboard.fnState"
  # Every app reads these once, when it launches; a new login relaunches all
  # of them.
  "NSGlobalDomain ApplePressAndHoldEnabled"
  "NSGlobalDomain AppleKeyboardUIMode"
  # The trackpad driver reads its gestures when the session starts.
  "com.apple.AppleMultitouchTrackpad Clicking"
  "com.apple.AppleMultitouchTrackpad TrackpadRightClick"
  "com.apple.AppleMultitouchTrackpad TrackpadThreeFingerDrag"
]
