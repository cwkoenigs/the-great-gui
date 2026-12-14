# local-042: Save scratch terminal steps as a runnable command

## Status

accepted

- **Date:** 2026-11-21
- **Context:** A person trying a sequence of shell commands wants to save the useful steps as one
  runnable Great GUI command. The first validation target is the local Mac build.
- **Options considered:** Explicit command submission through a scratch session, terminal transcript
  capture, and a script-only editor. Explicit submission gives the app a reliable record of which
  text the person intended to run while allowing a working directory to persist between steps.
- **Decision:** Add a Scratch Terminal with a command input and an embedded terminal.
  Track submitted commands in memory for the session. Let the person select steps in their
  original order and preview them in the existing command editor with the starting directory filled
  in. Save through `RegistryWriter`. Direct terminal input and output stay outside capture.
  Credentials for saved runs use the editor's existing Keychain references.
  The Terminal button opens a separate interactive login shell. Settings can remember a Snowflake
  CLI profile name for the current registry. New scratch shells receive that name, and the editor
  can attach it explicitly to a saved command. Snowflake CLI continues to own the connection
  configuration and credentials.
- **Consequences:** Commands can build on earlier steps such as `cd`. If a selected step depends on
  an earlier one, the person can include that step in the preview. The editor exposes the existing
  terminal setting so a saved sequence can also be run headlessly when it needs no prompts.
- **Validation:** The regression test uses a temporary registry and checks directory carryover,
  selection order, prompt reply handling, cancellation, and replay in a fresh shell.
  In the isolated app, `cd /tmp` and `pwd -P` were saved with the intervening echo step excluded.
  Replay returned `/private/tmp` and exited 0. `make check` passed.

| Phase | State | Exit criteria |
| --- | --- | --- |
| Discovery | Complete | The existing terminal, command editor, and registry writer provide the starting points. |
| Scope review | Complete | The approved workflow saves selected steps as a runnable command. |
| Implementation | Complete | The scratch session and editor handoff are covered by the regression test. |
| Local verification | Complete | The isolated app saved and reran the selected steps. |
| Cleanup | Complete | The README describes the workflow. The isolated test window remains available for a trial. |
