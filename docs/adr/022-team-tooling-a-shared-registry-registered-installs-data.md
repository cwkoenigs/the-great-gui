# local-022: Team tooling: a shared registry, registered installs, data back

## Status

proposed

To implement.

- **Date:** 2026-11-11
- **Context:** Clark stated what the app is for: agents will use it most; it is a safe spot for people's
  secrets, a secure way to interact with their machine, and the way the team pushes its tooling to them.
  Pushing tooling does not exist: an update delivers the app and its skills only. He also wants to push a
  command to one specific person, with installs registering and reporting back so pushes can be targeted.
- **Decision so far:** recorded in `docs/team-tooling.md`. Chosen: a personal command wins a clash of
  names; team entries arrive automatically each day; a push carries commands, secret checklists (names
  only), agent skills and tool installs (folding in `updater`); an install reports install facts, tool
  inventory, team command runs and secret checklist status, shown in Settings and on by default.
- **Open:** where the team registry lives (its own repository or this one), and the hub that installs
  register with and report to (git only, a small web service, or Snowflake at work). Clark left the hub
  as a to-implement on purpose.
- **Consequences:** Nothing is built. No install reports anything today.
