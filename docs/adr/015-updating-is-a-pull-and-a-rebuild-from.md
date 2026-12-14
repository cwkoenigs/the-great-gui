# local-015: Updating is a pull and a rebuild, from the shell or the app menu

## Status

accepted

- **Date:** 2026-11-10
- **Context:** Clark asked how the app updates itself. It did not: the bundle lives in the checkout and
  only `make app` renews it, while the shim and the skills are symlinks. He chose a `make update` target
  plus a menu item that runs it from inside the app.
- **Options considered:** a Sparkle-style updater with signed releases (far too much for one person's app
  on two Macs); a copy in /Applications that an update step recopies (one more thing to drift); pulling
  and rebuilding in place (chosen).
- **Decision:** `scripts/update.sh` notes whether the app is running (`pgrep -a`: from the app's own
  terminal the app is an ancestor, which macOS pgrep skips by default), pulls fast-forward only (stopping,
  with nothing rebuilt, when it cannot), runs `make install`, and, when run from a shell with the app open,
  quits it by Apple event, falls back to a signal, and reopens it. Run from the app (the environment says
  so), the script leaves the relaunch to the app: an Apple event from inside the app's own shell does not
  reach it, so the app quits itself when the run exits 0 and a detached shell reopens the bundle a second
  later. The app menu's Update…
  (and a button in Settings) runs `make update` in the checkout the bundle was built in, found two levels
  above `Bundle.main.bundleURL`, as an interactive run: the terminal look shows it on the rail, the modern
  look in a sheet that cannot be dismissed while the shell runs, because tearing the terminal down would
  kill the build. A build that is not inside a checkout gets a note saying where to update.
- **Consequences:** `start` no longer needs a loaded registry, so updating works when the registry file is
  broken. The history records the update as a tty run. A pull over uncommitted local changes is attempted
  and reported, not refused.
- **Validation:** `make update` from a shell with the app open; Update… from the app menu in the modern
  look, watched to the relaunch.
