# local-038: `--capture` puts a run's output in the result object

## Status

accepted

- **Date:** 2026-11-13
- **Context:** Under `--json`, `run` and `exec` stream the command's own output to stderr and the result
  object holds the exit code and the secret names. An agent had to capture stderr itself. Whether that
  was right had not been decided; Clark took the recommendation.
- **Decision:** The stream stays as it is. `run --json --capture` and `exec --json --capture -- …` also
  put the output in the object: `output` (masked exactly as the stream is, stdout and stderr in the order
  they arrived) and `output_truncated`. The newest 64 KB are kept, cut at a line. `--capture` without
  `--json` is refused (exit 2), as is `--capture` on an interactive command, whose output is a terminal's.
- **Consequences:** With `--capture` the child's stdout and stderr are pipes even when there is nothing
  to mask, so a program that checks for a terminal sees none. `tools install|update` do not take it.
- **Validation:** `testCaptureKeepsTheNewestBytesAndStartsAtALine`; run in the scratch instance: a plain
  run, a failing run, an `exec` with a made-up secret (`out •••••` and `err •••••` in `output`), 200 KB of
  output (65,531 bytes kept, `output_truncated` true, starting at a whole line), both refusals.
