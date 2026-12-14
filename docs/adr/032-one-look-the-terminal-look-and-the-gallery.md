# local-032: One look; the terminal look and the gallery are removed

## Status

accepted

- **Date:** 2026-11-13
- **Context:** The app had two looks over one model and the rule that a feature needs both. An audit
  (docs/state/) found the modern look half unseen and three of its screens unreadable, while every screen
  item cost twice. Clark: "remove terminal look".
- **Decision:** The window is the native one in `Sources/GreatGUI/Modern`. Removed: `Views/MainView.swift`
  (the 80-column window), `GalleryView.swift`, `GallerySession.swift`, the Look menu, the `look` and
  `theme` settings, ⌘T and ⌘⇧G, and the model state only the terminal look used (the parameter form,
  `secretsOpen`, `toolsOpen`, `cancel`, `activate`, `move`, `moveSelected`). `TerminalPane.swift`, the
  embedded terminal an interactive command runs in, moved to `Modern/`. `Sources/TerminalDesign` is kept
  whole: the window reads its colour roles, its mono face and the terminal palette from it, and its tests
  still run.
- **Consequences:** ⌥↑ and ⌥↓ reordering is gone; drag in the list remains. Esc no longer walks back
  through panes. A saved `look = terminal` setting is ignored. The grid primitives in `TerminalDesign`
  (Banner, Frame, SlashMenu and the rest) are now drawn by nothing in the app; cutting them is a later
  choice. local-006 to local-030 describe both looks where they say "the terminal look"; they are history.
- **Validation:** `swift build`, `swift test` (74 tests). The window was opened from a scratch bundle and
  clicked through after the change (docs/state/LOG.md).
