# local-024: Agents use stored secrets without approval

## Status

accepted

- **Date:** 2026-11-11
- **Context:** local-020 left approval per key open ("none for now"). Asked again whether any stored
  secret should need his approval before an agent uses it, Clark said: "no it doesnt need my approval".
- **Decision:** No approval, prompt or Touch ID when an agent uses a stored secret through `exec` or a
  registered command. This is settled, not a stopgap. `gate = true` stays what it was: a per-command
  choice by the person, and such a command runs only from the window.
- **Consequences:** The protection is what local-020 built: values stay in the Keychain, reach only the
  child's environment, and are masked in output. The record of what agents did is `great-gui history`.
  Do not add an approval step or a per-secret "ask" flag without Clark asking for one.
- **Validation:** None needed; no code changed.
