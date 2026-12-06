_: {
  # Home Manager's .zshrc runs the one compinit, against a cached dump; the
  # global one in /etc/zshrc would scan fpath again on every shell.
  programs.zsh.enableGlobalCompInit = false;
}
