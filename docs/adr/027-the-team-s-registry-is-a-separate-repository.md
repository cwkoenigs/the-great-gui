# local-027: The team's registry is a separate repository, joined by address

## Status

accepted

- **Date:** 2026-11-11
- **Context:** docs/team-tooling.md part 1 was planned with one question open: a separate team repository
  or a file in this one. Clark chose the separate repository, "as long as this can easily be ported to my
  work computer", where the git host is the company's and not GitHub.
- **Decision:** A second `commands.toml`, same format, in a clone at `~/.great-gui-team` (`GREAT_GUI_TEAM`
  overrides; a test registry gets its own `-team` folder). `great-gui team join ADDRESS` or Settings › Team
  clones it; the address is kept only as the clone's remote, so no host is named in the app.
  `Registry.loadAll` merges it behind the person's own: a personal command wins a clash and is marked
  `overridesTeam`; team commands are `origin == .team` and read-only, and editing one adds a personal copy.
  The daily look also runs `TeamSync.sync`: fetch, parse the incoming file, fast-forward only if it loads,
  then report added, changed and removed names. Team `[[file]]` pointers and the secrets team commands
  name are a checklist. `skills/NAME/` folders are linked into the agents, never over a skill that is there.
  `great-gui team init DIR` starts a team repository.
- **Consequences:** A team `schedule` is not armed (`teamSchedule` holds it): the agent chose this, since
  daily delivery plus a schedule is unattended remote execution; Clark may reverse it. A team command can
  still change under a name a person trusts, and they run it by hand. Tool installs are not in the push
  yet. Nothing is reported back (part 2). Leaving moves the clone to the Trash.
- **Validation:** `make check` (TeamTests: the merge, the held schedule, a broken team file). By hand,
  against a throwaway repository and a test registry: join, list, run, a refused edit and remove, a
  changed push, a push that does not parse, an override, leave. The window's Team views were not seen by
  the agent.
