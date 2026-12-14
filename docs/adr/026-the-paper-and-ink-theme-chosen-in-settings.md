# local-026: The Paper and Ink theme, chosen in Settings and on by default

## Status

accepted

- **Date:** 2026-11-11
- **Context:** After local-025 Clark showed the look he had meant: the theme of an app on his work
  machine, in photos of its stylesheet and of the app. Here it is called Paper and Ink (local-041). It shares the Data Science colours but is a light theme: paper ground, white square cards with
  a hairline, ink text, Georgia headings, mono uppercase labels and tags, teal-dark links.
- **Decision:** `TermPalette` names the token set: `paperInk` (the default) or `dsNext`, stored under
  `palette`, chosen in Settings › Look › Theme. `PaperInkTokens` puts the theme on the thirteen roles,
  so the terminal look takes it as it is. In the modern look the theme also brings its shapes, through
  `Palette`: `heading` (Georgia 500, -0.035em), `sectionLabel` and `pill` (mono, bold, 10pt, uppercase,
  0.12em), `panel` and `codeBlock` (white, square, hairline; no glass), `ground` (paper behind the list
  and the detail), and the link colour as the tint. The sidebar is the system's. The theme is light, so
  Appearance › System shows it light; Dark is the theme's ink section, derived.
- **Consequences:** The values were read off photos, not the file: check them against
  the theme's stylesheet on the work machine and copy changes here by hand. `Tokens.swift` stays
  generated. The theme has no outcome colours: ok / warn / err are ds-next's.
- **Validation:** `make check`; `make snapshot` of the terminal look. The modern look was not seen by the
  agent that built it (window access was declined): Clark checks it by eye.
