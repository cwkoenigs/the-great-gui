# local-001: A native SwiftUI app

## Status

accepted

- **Date:** 2026-11-09
- **Context:** A GUI manager for Clark's personal terminal commands, drawn like ds-next (the look only),
  on two Macs (home and work; the work machine is moving to a Mac), with macOS Keychain integration and
  security as requirements. No agent integration is wanted.
- **Options considered:**
  1. **Node server + React kit in a browser**: reuses ds-cli-design's React primitives verbatim; a localhost
     server that runs commands and would hand out secrets over a socket.
  2. **Python server + React kit in a pywebview window**: the same, in the language of ds-next and atlas;
     Keychain through `keyring`. Started, then withdrawn when Keychain and security were named.
  3. **Tauri or Electron**: the React kit in a native shell; Rust toolchain or a heavy runtime; still a web UI.
  4. **SwiftUI with Keychain Services and LocalAuthentication**: chosen. No listening port, secrets stay in
     process, Touch ID gating is first-class, builds with the command-line tools alone.
- **Decision:** One Swift package: `TerminalDesign` (the design system), `GreatGUI` (the app), with the
  registry, runner and secrets to follow as targets. VS Code with the Swift extension; Xcode optional.
- **Consequences:** The design system is ported rather than reused: a generator for the tokens and a
  rewrite of the primitives. Swift is a new language in Clark's repositories. The React kit stays the
  reference for the look.
- **Validation:** `swift build` and `swift test` pass with the command-line tools on macOS 27.2; the
  gallery snapshot matches the web kit's session page by eye.
- **Review date:** when the registry and runs are in.
