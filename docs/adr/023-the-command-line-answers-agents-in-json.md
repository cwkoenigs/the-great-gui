# local-023: The command line answers agents in JSON

## Status

accepted

- **Date:** 2026-11-11
- **Context:** Clark said agents will use the app most. Only `secrets` had `--json`; everything else
  printed lines made for a person, and errors were text on stderr.
- **Decision:** `--json` on every command that reports (`list`, `show`, `check`, `file`, `schedule`,
  `history`, `secrets`, `update-check`): one object on stdout through `CLI.emit`. In that mode `CLI.fail`
  prints `{"ok": false, "error", "fix"}` on stdout too. `show NAME` is new: one command in full, with
  `runnable_from_cli` and its parameters. `history [NAME] [-n N]` is new: what ran, with `exec` runs and
  the secret names they used, which is the record of what agents did. Exit codes are one set: 0 fine, 1
  not as it should be, 2 wrong or refused, 10 an update waiting. The file states carry their advice
  (`FileSecrets.State.advice`), in JSON and in the window alike.
  A word that is not a command now fails with exit 2; it used to fall through and open the window, where
  an agent with a typo would wait forever.
- **Consequences:** The JSON keys are now an interface: rename one and an agent breaks. `run` and `exec`
  stream the command's output as it is, with no envelope; `add`, `edit` and `remove` still answer in text.
- **Validation:** Each command with `--json` against the real registry, parsed by `python3 -m json.tool`;
  the error object for a missing name and for an invalid registry file.
