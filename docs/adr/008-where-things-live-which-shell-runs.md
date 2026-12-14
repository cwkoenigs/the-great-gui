# local-008: Where things live, which shell runs

## Status

accepted

Defaults, stated before the step and not objected to.

- **Date:** 2026-11-09
- **Decision:** The registry is `~/.great-gui/commands.toml`, written from the example on first launch,
  `GREAT_GUI_REGISTRY` overrides; it is watched and reloaded on change. Plain commands run in the login
  shell (`$SHELL -lc`, `GREAT_GUI_SHELL` overrides) with colour off and escapes stripped; interactive
  ones in an interactive login shell (`-lic`) inside SwiftTerm. History is `~/Library/Application
  Support/the-great-gui/history.json`, newest first, 500 entries, never a secret value.
- **Consequences:** Aliases work in the terminal frame, not in plain runs. `terminate` sends SIGTERM to
  the shell; children it started may outlive it (a process group is a follow-up). A command with a
  `keychain:` value or `gate = true` was refused until local-009.
