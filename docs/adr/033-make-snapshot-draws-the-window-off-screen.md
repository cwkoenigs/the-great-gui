# local-033: `make snapshot` draws the window, off screen

## Status

accepted

- **Date:** 2026-11-13
- **Context:** `make snapshot` drew only the terminal look, which is gone (local-032). Three screens of the
  window had shipped without anyone seeing them.
- **Decision:** `GreatGUI --snapshot DIR` builds the window in an `NSWindow` that is never shown, lets it
  lay out, and writes its view tree to a PNG: seven screens (commands, a finished run, a failed run, tools,
  secrets, history, an empty registry) in both themes, light and dark. Theme and appearance reach the
  views through the argument domain, so no setting is read or written. Each screen has its own model over
  the example registry with made-up status, a Keychain service nothing is stored under, and
  `AppModel.stage(...)` for rows and runs; a staged model never asks the Keychain.
- **Consequences:** What macOS draws with glass or vibrancy does not come out off screen: the sidebar's
  rows, glass toolbar buttons, the selected segment's label. Sheets are not drawn. A snapshot shows layout
  and theme, not those; the real window is still the proof.
- **Validation:** 28 files written and looked at; content and detail columns match the real window.
