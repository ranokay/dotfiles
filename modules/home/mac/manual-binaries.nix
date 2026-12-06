# Loose binaries under the manual tool exceptions in docs/manual.md. Doctor
# tolerates a binary in ~/.local/bin only when it is here or provided by Nix;
# the names are data so the doctor script carries no copy of the list.
{
  ardia = "Ardia CLI";
  codacy = "Codacy CLI";
  codacy-analysis = "Codacy analysis CLI";
  cmd = "Command Code";
  cmdc = "Command Code";
  "command-code" = "Command Code";
  commandcode = "Command Code";
  cua = "Cua";
  cua-driver = "CuaDriver CLI link; the cuadriver cask owns the app";
  cua-microvm-init = "Cua";
  cua-spacesd-linux-aarch64 = "Cua";
  cua-vz = "Cua";
  droppykit = "Droppy helper";
  lume = "Lume VM runtime";
  "N_m3u8DL-RE" = "N_m3u8DL-RE downloader";
  ocr = "OpenCodeReview";
  oxfmt = "Oxc formatter";
  oxlint = "Oxc linter";
  poetry = "Poetry, managed per project";
  serena = "Serena";
  serena-agent = "Serena";
  serena-hooks = "Serena";
  warp = "Warp TUI, a separate binary from the warp cask's app";
}
