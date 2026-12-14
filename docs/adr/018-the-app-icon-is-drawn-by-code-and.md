# local-018: The app icon is drawn by code and committed

## Status

accepted

- **Date:** 2026-11-10
- **Context:** The bundle had no icon, so Finder, the Dock and Spotlight showed the generic app. Clark
  asked for one and chose, when asked, a prompt glyph over the framed list and over another tool's mark.
- **Decision:** `assets/make-icon.swift` draws a prompt (❯ in the "you" voice, strong shading to accent,
  and a block cursor in the text colour) on a dark tile with one rule for a frame, in the design system's
  dark roles. `assets/make-icon.sh` turns it into `assets/AppIcon.icns` and `assets/icon.png`, both
  committed; `scripts/bundle.sh` copies the `.icns` into the bundle and names it in `Info.plist`.
- **Consequences:** A build needs no drawing step, so the command-line-tools build is unchanged. The six
  colours are repeated in the script, not read from `Tokens.swift`: a new token export that changes them
  means editing the script and running `assets/make-icon.sh`. One icon serves light and dark.
- **Validation:** `make app`, the signature verified, and the icon read back through `NSWorkspace` as
  Finder shows it.
