# local-006: The command-line tools build, and `@State`

## Status

accepted

The rule is open to review; Clark decides whether to keep it.

- **Date:** 2026-11-09
- **Context:** The package was promised to build with the command-line tools alone, so the work Mac needs no
  Xcode. The first such build failed: on the macOS 26 SDK, SwiftUI's `@State` is a macro whose plugin
  (`libSwiftUIMacros.dylib`) ships in Xcode and not in the tools (`/Library/Developer/CommandLineTools/usr/
  lib/swift/host/plugins/` has only the Observation and Swift macros). A probe package showed `@State` is
  the only affected wrapper: `@Environment`, `@AppStorage`, `@Binding`, `@StateObject`, `@Observable`,
  `@FocusState` and `@SceneStorage` all compile with the tools. Xcode 27.2 was installed on the home Mac
  during the session, so both toolchains are available here.
- **Options:** require Xcode on every Mac and use `@State` freely; or keep the tools-only build by holding
  view state in `@StateObject` / `@Observable` models.
- **Decision:** For now the second: `Term`'s measured width moved to a `@StateObject`; `make check` is run
  under both toolchains. Whether to keep this rule as the app grows is Clark's call.
- **Validation:** `DEVELOPER_DIR=/Library/Developer/CommandLineTools swift build --scratch-path .build-clt`
  passes; `swift build` and `swift test` pass under Xcode 27.2.
- **Review date:** when the registry views are written.
