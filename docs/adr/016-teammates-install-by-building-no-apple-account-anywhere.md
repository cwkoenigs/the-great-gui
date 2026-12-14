# local-016: Teammates install by building; no Apple account anywhere

## Status

accepted

- **Date:** 2026-11-10
- **Context:** Clark wants his team to use the app as end users, and the agreement from the start was no
  Apple account. A downloaded app needs a Developer ID and notarization to pass Gatekeeper on current
  macOS, whatever it is written in; that is a platform rule, not a cost of Swift.
- **Options considered:** a Developer ID through the company's or a personal Apple Developer membership
  (not now); a downloadable zip with Sparkle and the self-signed certificate (Open Anyway once per Mac,
  hosting without a login, a public zips-only repository or a company server; kept as the next step if the
  install command proves too much); installing by building on each Mac (chosen).
- **Decision:** `scripts/install.sh`, run once from a terminal: checks macOS 26, installs Apple's free
  command-line tools when absent, clones over HTTPS (port 22 is often closed on office networks; the gh
  login or a token authenticates the private repository), pulls, installs JetBrains Mono through Homebrew
  when Homebrew is there, runs `make install`, makes `~/.great-gui` a git repository, and opens the app.
  `make install` also links the bundle into `~/Applications` so Spotlight launches it. From then on the
  app menu's Update… keeps the copy current. Registries stay personal: the example on first launch, or a
  clone.
- **Consequences:** Each Mac compiles its own copy (about a minute) and needs read access to the private
  repository, so teammates are added as collaborators. The Keychain's one-time prompts per secret remain
  unless the Mac makes the self-signed certificate. The same installer serves the work Mac.
- **Validation:** Run from outside any checkout with `GREAT_GUI_HOME` pointing at a scratch folder: cloned,
  built and linked in 45 seconds; the links were then pointed back at the real checkout with `make install`.
