# local-028: Tools are listed by the registry and installed only when asked

## Status

accepted

- **Date:** 2026-11-12
- **Context:** The fourth thing a team push carries (docs/team-tooling.md) was tool installs, which the
  separate `updater` project did for one person. Clark chose, on 2026-11-12: a pushed tool installs on a
  click and never by the sync; the methods are brew, cask, uv and script at first; a person can list their
  own tools as well as the team's; updates are reported daily and applied on a click.
- **Decision:** A `[[tool]]` entry in `commands.toml`, the person's or the team's: `name`, `desc`, `method`,
  `pkg`, `bin`, `requires`, and for `script` its own `install` and `update` lines. The package managers
  derive their lines; `pkg` and `bin` are held to plain names so nothing else reaches a shell. A personal
  tool wins a clash and the team's are marked. `ToolProbe` writes one shell script that asks Homebrew, uv
  and PATH what is there, and parses the answer; `ToolRunner` runs it in the login shell. The daily look
  asks what is behind with `versions: false`, so it executes no line and no program a registry names.
  Installing and updating are `great-gui tools install|update` or the Tools screen (⌘U), where the run is
  in an embedded terminal so a password prompt can be answered. A sync reports new team tools by name.
- **Consequences:** `updater` (`cwkoenigs/update-gui`) is superseded and can be retired once its registry
  is copied over as `[[tool]]` entries. A script tool cannot be told to be behind, so it is updated only
  when named, or by `tools update` when it has its own `update` line. A tool found on PATH that its
  package manager did not install is shown and left alone. A team `script` tool is a shell line from the
  team that runs when the person installs it: the window shows the line first (hover), `--json` carries it.
  There is no form for adding a tool in the window; the command line and the file do it. pipx, pip, npm,
  cargo and go are not methods yet.
- **Validation:** `make check` (ToolsTests: loading and its named mistakes, the status parse, a missing
  manager, the quiet daily look, requirement order, the team merge, add and remove). By hand against a
  test registry: status, `--check`, `--json`, add, remove, install, update, a failing installer. That
  hand test used real `brew` and `uv` entries and so changed Clark's Mac (ripgrep installed then removed,
  uv and one uv tool's packages upgraded); AGENTS.md now says to test with `echo` script tools.
