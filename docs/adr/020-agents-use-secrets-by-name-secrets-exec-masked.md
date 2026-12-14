# local-020: Agents use secrets by name: `secrets`, `exec`, masked output, a skill

## Status

accepted

- **Date:** 2026-11-11
- **Context:** Clark asked whether his agents could easily use the store, as in "use key x to connect to
  database y". An agent could only reach a secret through a registered command, could not list what was
  stored, had no skill for it, and `great-gui run` printed output unmasked.
- **Options considered:** an approval (Touch ID) the first time an agent uses each key, or none. Clark
  chose none for now: the point is to keep values out of plain text, chats and shell environments, not to
  gate each use.
- **Decision:** `great-gui secrets [--json]` lists names (secrets and files), stored or missing, and their
  users; no flag prints a value. `great-gui exec [--env KEY=keychain:NAME]… [--env-file keychain:NAME]
  [--cwd DIR] -- COMMAND…` runs one unregistered command through `RunEnvironment.build`, so the value goes
  from the Keychain to the child's environment only. `CLI.runMasked` passes stdout and stderr through the
  redactor line by line, for `exec` and for non-interactive `run` (so a scheduled run's log is masked
  too); a value of several lines is also masked per line. Each `exec` lands in the history as mode `exec`
  with the secret names it used. `skills/use-secret` tells agents the three rules and the shapes.
- **Consequences:** Anything that can run `great-gui` as the user can use any stored secret without a
  prompt. Masking stops accidental display, not a command that sends the value elsewhere or writes it to
  a file; approval per key remains the follow-up if that matters. With something to mask, output reaches
  the terminal a line at a time and a prompt without a newline waits for the end; a run with no secrets,
  and an interactive one, keep the terminal as before.
- **Validation:** Live against a scratch registry and Keychain service: `secrets` and `--json`, `exec`
  with a secret, with an env file, with several words and with one shell line, the exit code, the mask on
  stdout and stderr, a missing secret, and the history entry.
