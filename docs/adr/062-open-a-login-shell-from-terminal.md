# local-062: Open a login shell from Terminal

## Status

accepted

- **Date:** 2026-11-28
- **Decision:** The Terminal sidebar item opens an interactive login shell in the main pane. Keep its process and scrollback across navigation. Record Commands opens a separate shell for deliberately collecting reusable steps.
- **Consequences:** Interactive programs receive input directly. Users can leave Terminal and return to the same program or working directory. Only the recorder feeds steps to Save as Command.
