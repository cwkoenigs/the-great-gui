# local-040: A Mac starts in dark ds-next; the dog and the cat stay in the window

## Status

accepted

- **Date:** 2026-11-13
- **Context:** Paper and Ink light was the default (local-026). Clark, after seeing both, preferred the dark
  ds-next theme with the cat and the dog. The animals had been always on screen in the terminal
  look's header; after local-032 they showed only on empty screens and in About.
- **Decision:** Until a choice is made in Settings, the theme is ds-next (`TermPalette.fallback`) and the
  appearance is dark (`Palette.defaultAppearance`). The dog and the cat sit at the foot of the sidebar
  with the name and version, in every theme, and open About (`Mascots` in `Kit.swift` draws them at any
  height). ds-next got its own buttons and panels from the theme, rounded and in steel, so no view and
  no palette uses a glass effect any more.
- **Consequences:** A Mac that already chose a theme or an appearance keeps it. Paper and Ink is one setting
  away and unchanged. local-036's note that glass remains inside `Palette` for ds-next no longer holds.
- **Validation:** A scratch bundle with no saved settings opened in dark ds-next; a run, Tools and the
  command form were looked at in it. `make check`.
