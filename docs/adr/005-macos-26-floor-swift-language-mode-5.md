# local-005: macOS 26 floor, Swift language mode 5

## Status

accepted

- **Date:** 2026-11-09
- **Context:** Clark set macOS 26 as the oldest release the app must run on. The Swift 6 toolchain's strict
  concurrency would slow a scaffold.
- **Decision:** `platforms: [.macOS(.v26)]`; `swiftLanguageModes: [.v5]`.
- **Review date:** before the Keychain and runner targets, which are where concurrency matters.
