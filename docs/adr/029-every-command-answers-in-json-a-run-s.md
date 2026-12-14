# local-029: Every command answers in JSON; a run's own output goes to stderr

## Status

accepted

- **Date:** 2026-11-12
- **Context:** local-023 gave `--json` to the commands that report. The ones that act (`add`, `edit`,
  `remove`, `pause`, `resume`, the `file` actions, `schedule sync`) still answered in text, and `run` and
  `exec` had no result an agent could parse.
- **Decision:** `--json` on every command but `path`, `version` and `help`, one object on stdout each.
  `add` and `edit` answer with the command as it now is; `file store` and `restore` answer with one result
  per file. With `--json`, `run`, `exec` and `tools install|update` send the command's own output to stderr,
  masked as before, and print `{"ok", "code", "seconds", …}` when it ends. For `exec`, only a `--json`
  before the `--` is ours. The exit code is unchanged.
- **Consequences:** The output is not inside the object: the agent chose a stream on stderr over a captured
  string, so long or binary output is not buffered and nothing changes for a command that needs a terminal.
  An agent that wants only the result reads stdout; one that wants the output reads stderr. Clark may
  prefer the output captured in the object instead.
- **Validation:** `make check`. By hand in a test instance: each command with `--json` parsed as one
  object, with its exit code; `exec -- echo --json` passes the flag through.
