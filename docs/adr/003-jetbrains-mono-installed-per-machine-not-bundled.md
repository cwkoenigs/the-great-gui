# local-003: JetBrains Mono installed per machine, not bundled

## Status

accepted

- **Date:** 2026-11-09
- **Context:** The design names JetBrains Mono as its one typeface, with Menlo and SF Mono as fallbacks.
  A native app has to choose how to get it. Clark chose, when asked.
- **Decision:** Installed on each Mac (`brew install --cask font-jetbrains-mono`); the app asks for it by
  name and falls back to SF Mono when it is missing. Nothing is downloaded by the build.
- **Consequences:** A per-machine step, which fits updater's registry. Without it the look is close, not
  exact.
