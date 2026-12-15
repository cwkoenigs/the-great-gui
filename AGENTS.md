# AGENTS.md

A native Mac manager for Clark's terminal commands, drawn with the ds-next terminal design system.
Swift package (TerminalDesign, Registry, Runner, Secrets, GreatGUI); VS Code; builds with the command-line tools alone.

- Build: `swift build` · Test: `swift test` · Check: `make check` · App: `make app` · Look: `make snapshot` (draws the window's screens off screen; the sidebar's rows and glass controls do not draw)
- One look (decision local-032): the native window in `Sources/GreatGUI/Modern`. The terminal look and the gallery are gone; do not bring them back. `Sources/TerminalDesign` stays for the colour roles, the mono face and the embedded terminal's palette.
- `Sources/TerminalDesign/Tokens.swift` is generated: change canon's terminal design export, then `make tokens`.
- Two themes fill the colour roles (decision local-026): `dsNext`, which with the dark appearance is what a Mac starts in (decision local-040), and `paperInk` (Paper and Ink), kept by hand in `Sources/TerminalDesign/PaperInk.swift`. One visual language (decision local-036): a view takes its shapes, selection, fields, tabs, chips and table rows from `Palette` and `Modern/Kit.swift` (`heading`, `kicker`, `sectionLabel`, `pill`, `panel`, `codeBlock`, `primaryButton`, `secondaryButton`, `selected`, `fieldBox`, `LabeledField`, `formSection`, `SheetFrame`, `Screen`, `HeaderRow`, `tableRow`, `Tabs`, `chip`, `rowAction`, `NoteLine`, `EmptyState`). Never a literal corner radius, capsule or glass effect in a view, never a system `Table`, a grouped `Form`, a segmented picker or the system's list selection. A new screen is a `Screen`; a new sheet is a `SheetFrame`.
- The web kit in canon (`terminal-design/design-system/components/terminal/*.jsx`) is the reference for every primitive's look.
- A model built for a test or a snapshot takes `Snapshot.inertScheduler(in:)`, a throwaway `SecretStore` service and `watch: false`. The default scheduler reconciles real launchd jobs for its own registry. Tests and snapshots must use the inert scheduler even for an alternate registry.
- No `@State` (decision local-006): view state lives in `@Observable` / `ObservableObject` models under `@StateObject`.
- The repository is public (decision local-041): never name an employer, a work product, a work host or a path on a work machine in code, a doc or a commit message.
- Ask Clark before adding a dependency, changing the macOS floor, the bundle identifier or the signing setup.
- Schedules are launchd agents written by `Scheduler.sync` from the registry's `schedule` phrases; never hand-write a LaunchAgent for a command, and keep the folders and labels behind their `GREAT_GUI_*` overrides so a test instance stays apart from the real agents.
- Adding, editing, removing and reordering a command go through `RegistryWriter` only (`append`, `replace`, `remove`, `reorder`): the ⌘N/⌘E form, `great-gui add|edit|remove` and the `add-command` skill. It rewrites one block and keeps the rest of the file; never regenerate the whole file. The registry format is in README; `Registry.parse` must stay loud about mistakes (strict keys, named fixes).
- Decisions go in `docs/adr/`, one file each, as the Shared knowledge section says; `decision local-NNN` in a comment or a doc is `docs/adr/NNN-….md`. Secrets never go in the registry, the history, a log or a message. Values are read in two places only: `RunEnvironment.build` (a run's environment, for the window and `great-gui run`) and `FileSecrets` (a whole file, between its Keychain item and its path); neither returns a value to a view.
- To use a stored credential yourself, follow `skills/use-secret`: `great-gui secrets` for the names, `great-gui exec --env KEY=keychain:NAME -- …` to run with one. Never ask for, read or print a value. Every path that prints a command's output on the command line goes through `CLI.runMasked`.
- Agents are the main users of the command line (docs/team-tooling.md). Every command takes `--json` (add it to `CLI.reporting`, answer with exactly one `CLI.emit`; under `--json` nothing else may reach stdout, so a run's own output goes to stderr), reports errors through `CLI.fail`, and keep the exit codes: 0 fine, 1 not as it should be, 2 wrong or refused, 10 update waiting.
- The team's registry (decision local-027, `Sources/Registry/Team.swift`, `Sources/GreatGUI/Model/TeamSync.swift`) is a second `commands.toml` in `~/.great-gui-team`, cloned from an address the person gives. Read with `Registry.loadAll`; write only the person's own file (`Registry.load(from:)` plus `RegistryWriter`). Never write, commit or push in the team folder, never arm a team schedule, and never hard-code a git host: the address lives in the clone's remote.
- Tools (decision local-028, `Sources/Registry/Tools.swift`, `ToolRunner`, `CLI+Tools.swift`) are `[[tool]]` entries, the person's and the team's. A look (`ToolProbe.script`) asks package managers and PATH only; the daily one passes `versions: false` and must never execute a line or a program a registry names. Install and update run only when asked: a button, or `great-gui tools install|update`. Never install from a sync. When testing, use `script` tools whose lines are `echo`: a real `brew` or `uv` entry changes this Mac.
- Secret values never leave the Mac they were stored on: no export, import, sync or cloud backend for secrets or `[[file]]` contents, ever. Only the pointers travel; keep `path` written with `~`.

<!-- miki:start -->
## Shared knowledge

The team wiki is at `../miki-wiki/wiki/index.md`. It collects every project's `docs/`. Before you use a data store, service or repo, look it up in the wiki and follow what other projects learned about it.

In the same change as the work, keep these up to date:

- `docs/wiki.md`: two sentences on what this project is; `## Uses`, one line for each platform, service or repo it depends on, not libraries (`- Name — what for`); `## Key docs`, a link to each doc that matters most. When the thing is another project in the wiki, say what of it this project runs, reads or must agree with, in brackets right after the name and in code font: `- ds-next (`ds-next mcp`, `ds-next decide`) — what for`. miki looks for each in that project. This page is the home page of the project's docs: below what you write, miki keeps `## Pages`, a link to every file in `docs/`. Leave that list alone.
- `docs/log.md`: one line for each change to what the project uses, runs on or decides, newest last: `- YYYY-MM-DD — what changed, and why`.
- `docs/notes/`: one short file for each fact you learn that the code does not show: units, codes, quirks of the data, what a teammate told you. Another project will need it.
- `docs/adr/`: Write each decision as `docs/adr/NNN-name.md`, one decision per file: a `# ` title, then `## Status` with proposed, accepted, superseded or rejected on the next line. When it replaces a decision, add a line `Supersedes: ADR-NNN`, or `Supersedes: project/ADR-NNN` for another project's, and set this project's replaced decision to superseded.

`docs/status.md` holds what is open right now, so that the next session, yours or anyone's, picks up where this one stopped. Read it before you start. It is the only place for this: write no handoff note, and keep no status in your own memory.

- One line for each open thing, under `## Waiting on <name>` (one section for each person an answer or an action has to come from, the person you work for first), `## Known wrong` (found and not fixed) or `## Next` (what can be done without an answer). A section with nothing in it is taken out.
- A line says what is open, the date it came up, and where the detail already is: a pull request, a file, an email by its date. Do not repeat the detail. For someone outside the team, add how they were last reached: email, call or visit, and the date. When you are told of a call or a visit, put it on the line in that turn.
- Add the line in the turn a thing is left open: before you ask a question in chat, and before you end with something found and not fixed. Take the line out in the change that closes it. Change only the lines that changed, since another session may be writing the file too.
- A line can stop being true with no change here: the wiki was corrected, a file was dropped, someone else did the work. So when you read the file at the start, check each line against what it points to in this repo and in the wiki, as they are now. Take out a line that is no longer true, and bring a line up to date when its details have changed. A line that waits on a person stays until that person answers.
- Commit it with the work, or alone, the way this repo takes a change to its docs, when no work carries it.
- When asked what is next or where things stand, bring the file up to date first, then answer from it.
- Text written to or by someone outside the team, such as a draft reply or an email, stays out of git. Keep it in a folder git ignores and put its path on the line.
<!-- miki:end -->
