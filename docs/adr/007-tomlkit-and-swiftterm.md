# local-007: TOMLKit and SwiftTerm

## Status

accepted

- **Date:** 2026-11-09
- **Context:** The registry is TOML, like updater's and ds-next's config; interactive commands need a real
  terminal. Clark chose both, when asked, over an in-house TOML subset parser, a JSON registry, and
  handing interactive commands to Terminal or iTerm.
- **Decision:** TOMLKit (full TOML, toml++ core) decodes `commands.toml` strictly: an unknown key is an
  error. SwiftTerm's `LocalProcessTerminalView` is the embedded terminal, drawn in the design's colours
  (`TerminalPane`). The app links only SwiftTerm itself: its swift-png dependency applies to other
  platforms and swift-argument-parser to its own executables.
- **Consequences:** Two third-party packages to watch. The decoder reports a wrong type as a missing key,
  so `Registry.parse` consults the TOML table and a small schema to say "must be true or false" instead.
- **Validation:** `RegistryTests` (messages, substitution, quoting, filter, the example file);
  `RunnerTests` (order, exit code, redaction, colour off, cwd, a failed launch). Both toolchains build.
