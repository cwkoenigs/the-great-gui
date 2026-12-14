# local-021: The app looks for a newer version daily and installs nothing

## Status

accepted

- **Date:** 2026-11-11
- **Context:** Updating was a pull and a rebuild on request (local-015), so a second Mac or a teammate
  had to know there was something to pull. Clark asked whether it self-updates and, offered a quiet check
  that shows Update available without installing, said yes.
- **Decision:** `UpdateCheck.run` does `git fetch --quiet` in the checkout the bundle was built from and
  counts `HEAD..@{u}`, with `GIT_TERMINAL_PROMPT=0`, a batch-mode ssh and a timeout, off the main thread.
  The model looks at launch and when the app becomes active with the last look a day old. A result shows
  as Update available in the sidebar's foot (modern) or a line above the toolbar (terminal), with the
  subjects on hover; clicking is Update…. Settings has the switch (`checkForUpdates`, on), the status and
  Check Now; the app menu has Check for Updates; `great-gui update-check [DIR]` exits 0, 10 or 1.
- **Consequences:** A fetch changes the checkout's remote-tracking refs and nothing else. A Mac without
  network or access sees no notice and no error outside Settings. Installing stays a deliberate click.
- **Validation:** `great-gui update-check` against a scratch clone made one, then seven, commits behind
  (count, subjects, "and N more"), after a pull, on a folder with no upstream, and on this checkout.
