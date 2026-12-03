# Machine identity. Every module reads these values; no other file holds a
# literal username, full name, email, home directory or hostname.
{
  username = "ranokay";
  fullName = "Yuuta";
  email = "github@ranokay.com";
  homeDirectory = "/Users/ranokay";
  hostname = "mac";

  # Homebrew cleanup. `zap` uninstalls every cask that homebrew.casks does
  # not declare and deletes its data, so flip it only after the inventory in
  # [#1](https://github.com/ranokay/dotfiles/issues/1) is approved.
  homebrewZap = false;
}
