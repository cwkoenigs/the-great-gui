# local-013: A second, native look over the same model

## Status

accepted

- **Date:** 2026-11-09
- **Context:** Clark meant a modern UI that follows the terminal design, as native to macOS 27 as possible,
  on a Mac fleet where 26.7 must still run it. The SDK showed what 27 adds to SwiftUI: 35 declarations
  (document APIs, `reorderable`, `TabsPickerStyle`, navigation transitions) against 319 for 26.0, the
  Liquid Glass release. Clark chose: the terminal design's roles for palette and type, modern as the
  default look, the menu-bar extra later, the floor kept at 26.
- **Decision:** `Sources/GreatGUI/Modern`: `NavigationSplitView` (sidebar · commands · detail), stock
  glass chrome, `.glassProminent` Run and `.glass` Stop, `ToolbarSpacer`, `scrollEdgeEffectStyle`,
  `glassEffect` capsules for the status chip and the history stats, `ContentUnavailableView` for empty
  states, `Table` for secrets and history, sheets for ⌘N and for a secret, a `Settings` scene; the
  detail's Output · Terminal · History picker is `.tabs` under `#available(macOS 27, *)` and segmented
  otherwise. `Palette` maps the terminal roles onto what the app draws itself. The look is an
  `@AppStorage("look")` the Look menu and Settings switch; the window's content swaps.
- **Consequences:** Two looks means two views per new feature until one wins. Offscreen snapshots do
  not draw glass, so the modern look is verified live. The sidebar selection is bound through an
  optional so SwiftUI never picks a row on its own.
- **Validation:** Driven live on a test instance: run with streamed output and the status chip, a
  parameter run, the terminal tab with the shell and its end, the Secrets and History tables, the ⌘N
  sheet. Tests unchanged (34); both toolchains build.
