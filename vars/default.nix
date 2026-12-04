# Machine identity and policy switches. Every module reads these values; no
# other file holds a literal username, full name, email, home directory or
# hostname, and a switch that flips one line of a module lives here too.
{
  username = "ranokay";
  fullName = "Yuuta";
  email = "github@ranokay.com";
  homeDirectory = "/Users/ranokay";
  hostname = "mac";

  # Homebrew cleanup. `zap` uninstalls every cask that homebrew.casks does
  # not declare and deletes its data, so flip it only after the inventory in
  # [#1](https://github.com/ranokay/dotfiles/issues/1) is live: `mac doctor`
  # exits 0 and `mac diff` reports no drift and no casks to remove. The stable
  # t3-code cask must also be gone from `brew list --cask`; its zap list shares
  # com.t3tools.t3code data with T3 Code (Nightly), the running agent host.
  homebrewZap = false;
}
