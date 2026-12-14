# local-030: Nine install methods, a form for tools, team changes spelled out, ink buttons

## Status

accepted

- **Date:** 2026-11-12
- **Context:** Clark asked the agent to keep going through the open list without stopping to ask. These
  are the choices made on the way; each is small and can be reversed.
- **Decision:** (1) `pipx`, `pip`, `npm`, `cargo` and `go` join the tool methods, with the lines `updater`
  used; `great-gui tools methods` prints every method's lines. npm can say a tool is behind; the others
  cannot. A `go` tool is found on PATH by `bin`, which defaults to the last part of its module path.
  (2) A tool can be listed and taken off the list in the window: a sheet in the modern look, three fields
  (name, method, package or install line) on the terminal look's tools screen. (3) After a sync,
  `TeamSync.what` says what changed in each changed team command: the run line both ways, secrets gained
  or lost, the suggested schedule, the gate. (4) In Paper and Ink the one button a panel or sheet is for is
  the theme's ink button (`primaryButton`), a second one is outlined (`secondaryButton`), and a mono
  kicker sits above each detail title. Toolbar buttons stay the system's.
- **Consequences:** The ink button's sizes (12pt semibold, 14 by 7 padding, a 1pt outline) are the agent's
  guess, not read from the theme's stylesheet; they are to be checked with the colours on the work Mac.
  The pipx, pip and cargo parsers were written from the tools' documented output and are tested on
  sample text only: this Mac has none of them installed with anything in them.
- **Validation:** `make check` (ToolsTests gained the other managers, with npm's real output from this
  Mac). `make snapshot` shows the terminal look's tools screen with the form. The team change was tried
  against a throwaway repository. The modern look was not seen by the agent.
