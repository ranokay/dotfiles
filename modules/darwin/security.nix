_: {
  # Touch ID for sudo, through /etc/pam.d/sudo_local, which macOS updates
  # leave alone.
  security.pam.services.sudo_local.touchIdAuth = true;
}
