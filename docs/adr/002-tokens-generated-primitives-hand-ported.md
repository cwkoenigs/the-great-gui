# local-002: Tokens generated, primitives hand-ported

## Status

accepted

- **Date:** 2026-11-09
- **Context:** The design system's values exist once in ds-cli-design's `tokens.json`; dashboard-style
  builds its CSS theme from the same file.
- **Decision:** `scripts/gen_tokens.py` writes `Tokens.swift`; `make check` fails when it is stale. The
  primitives are written by hand as SwiftUI views on a fixed line grid, one `AttributedString` per row,
  with the grid arithmetic in pure functions (`Draw`) that the tests cover. Names: `ResultLine`,
  `SlashMenu`, `Draw.key`. Deviations: `Banner` takes a name; its `┬` aligns with `┴`. Kept for fidelity:
  the menu footer's `▼`, retired in the tokens, to be raised in ds-cli-design.
- **Consequences:** A new export is `make tokens` plus a read of the component diffs; the primitives do not
  regenerate. ds-cli-design's `check.py` compares canon-lib to the tokens; a Swift check is a follow-up.
- **Review date:** the next design export.
