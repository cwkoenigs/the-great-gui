# local-037: A team command's schedule stays held back; a copy offers it as a switch that starts off

## Status

accepted

- **Date:** 2026-11-13
- **Context:** A team schedule was never armed by a sync (local-027), but the form that copies a team
  command was prefilled with the team's schedule, so Save armed it without saying so. Clark had not
  confirmed either behaviour; he took the recommendation.
- **Decision:** The copy form's schedule field starts empty. The team's schedule is shown as a switch,
  "Also run it by itself on this Mac, daily at 03:00", off, with what on and off mean. Any non-empty
  schedule in the form shows "Saving arms it". The rest of local-027 stands.
- **Consequences:** Copying a scheduled team command and pressing Add gives a command that runs only
  when asked. `great-gui add NAME` for a team command's name never copied the schedule and still does not.
- **Validation:** `testACopyOfATeamCommandDoesNotCarryItsSchedule`; the form seen on screen with the
  switch off and the schedule empty; the scratch agents folder stayed empty.
