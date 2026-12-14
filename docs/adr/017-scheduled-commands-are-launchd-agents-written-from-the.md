# local-017: Scheduled commands are launchd agents written from the registry

## Status

accepted

- **Date:** 2026-11-10
- **Context:** Clark asked whether the app could run commands on a schedule, or act as a scheduler. He
  chose, when asked: launchd from the registry, readable phrases, pause and resume, the last run's log in
  the window, and a notification on failure. The self-signed certificate went in first (local-010's step,
  done from the command line with two system dialogs), because background runs read the Keychain and only
  a stable signature keeps it from asking after every rebuild.
- **Options considered:** an in-app timer (nothing runs with the window closed: not a scheduler); cron
  syntax (familiar, less readable, and some forms do not map onto launchd's calendar intervals); launchd
  agents from a `schedule` phrase (chosen).
- **Decision:** `Schedule` in the Registry module parses `every 15m`, `hourly [:MM]`, `daily HH:MM`,
  `weekdays|weekends HH:MM`, `mon,thu HH:MM` and `monthly D HH:MM`, reads back as English and gives the
  next calendar occurrence; a gated, interactive or default-less-parameter command cannot carry one, loudly.
  The `Scheduler` module writes one LaunchAgent per scheduled command (program: the app's own binary, `run
  NAME`; the GREAT_GUI_* overrides and the shell in its environment; stdout and stderr to one log per
  command), and `sync` makes the agents folder match the registry: written and loaded, rewritten after
  unloading, unloaded and removed, or left alone. A paused command is remembered in Application Support and
  stays unloaded through syncs. The app syncs on every registry reload and the command line after every
  write. `great-gui run` records every run in the history (`cli` or `sched`), frames a scheduled run's
  output with a header and footer, trims the log past a megabyte, and posts a notification on a non-zero
  exit; the window asks for notification permission once a schedule exists. Labels, folders and the state
  file follow environment overrides so a test instance never touches the real agents.
- **Consequences:** The history file is now written by two processes, so both go through `append`
  (load, insert, save) and the window watches the file. An interval's next run is only known after its
  first run; the window says "within 15 minutes" until then. Logs are plain files anyone can read; a
  scheduled command that prints a secret prints it into its log. Removing the app leaves the agents until
  `great-gui schedule sync` or `make uninstall` is extended to remove them (a follow-up).
- **Validation:** `ScheduleTests` (phrases, English, errors, next occurrence, registry conflicts) and
  `SchedulerTests` against a fake launchd (plist content, sync idempotence, rewrite and removal, pause and
  resume, log sections and trimming). Live: a one-minute schedule on the test registry, watched to its
  first run in the window and in launchd.
