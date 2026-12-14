# local-011: Three doors, one writer

## Status

accepted

- **Date:** 2026-11-09
- **Context:** Adding a command meant editing TOML by hand. Clark asked whether that was a repeatable
  process and chose, when asked, all three doors: a ⌘N form, a `great-gui add` command line, and an
  `add-command` agent skill in the style of updater's add-package.
- **Options considered:** rewriting the whole file through TOMLKit's encoder (loses comments and order);
  appending a rendered block (chosen); swift-argument-parser for the flags (declined: a few flags, no new
  dependency).
- **Decision:** `RegistryWriter` builds a command from text, validates it by rendering and parsing it with
  the loader (so every rule and message is the loader's), appends one block to the file as it is, re-parses
  before writing, and refuses an existing name. The form, `CLI.add` and the skill (which drives the CLI) all
  go through it. `bin/great-gui` runs the binary inside the app bundle so the Keychain sees the same app;
  `make install` links it into `~/.local/bin` and the skills into the agents' skill folders.
  `great-gui run` refuses gated commands: Touch ID belongs to the window.
- **Consequences:** Editing and deleting a command remained file edits until local-014. Hand-parsed flags:
  `--help` is the reference. The CLI prints the design's glyphs without colour.
- **Validation:** `RegistryWriterTests` (specs, quoting, round trip, append, duplicates, hand-written text
  kept, auto-commit only in a repository); the form and the CLI driven live on a test instance.
