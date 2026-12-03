# GPUI is a thin client over the mac CLI

The deferred v2 GUI uses GPUI and reads `mac status --json` and `mac diff --json`; its apply action calls `mac apply`, and it never writes defaults, packages or configuration itself. The CLI contract lands first so the GUI cannot become a second source of truth; Rune is not used.
