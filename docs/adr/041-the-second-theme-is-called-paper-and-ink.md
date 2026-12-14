# local-041: The second theme is called Paper and Ink, and the repository is public

## Status

accepted

- **Date:** 2026-11-17
- **Context:** Clark installs the app on a second Mac without signing in to a git host there, so anyone
  must be able to read the repository. The second theme carried the name of the place its look came
  from: in the code, in Settings and in these decisions.
- **Decision:** The theme is `paperInk`, "Paper and ink" in Settings, kept in
  `Sources/TerminalDesign/PaperInk.swift` (`PaperInkTokens`; `Palette.paper` where a view asks which
  shapes to draw). Its colours and shapes are unchanged. Earlier entries here were reworded to the new
  name. The public repository starts from one commit; the history before it is kept privately.
- **Consequences:** A Mac that had chosen the theme under its old stored name starts in ds-next again
  and picks Paper and Ink in Settings once; no code reads the old name. Nothing that names an employer,
  a work product or a file on a work machine goes into this repository, a commit message included.
- **Validation:** `make check`. No file and no commit in the public repository carries the old name.
