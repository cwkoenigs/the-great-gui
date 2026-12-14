# local-031: A mirror on the team's own git host

## Status

accepted

- **Date:** 2026-11-12
- **Context:** Clark's company will not use GitHub. He can pull from it on the work Mac; teammates
  install and update from the company's git host, which he sets up himself.
- **Decision:** `scripts/mirror.sh` (`make mirror TO=ADDRESS`) keeps a second remote named `mirror` in
  the checkout, pulls from the checkout's own remote and pushes the same branch and tags there. It never
  forces a push and refuses a checkout with uncommitted changes. The address lives only in that
  checkout's git config. The team's registry needs no tool: its remote is changed with git and each Mac
  joins the new address. The installer's message when a clone fails no longer names GitHub.
- **Consequences:** A teammate's copy follows the mirror, so a new version reaches them only after
  `make mirror` is run again; a scheduled personal command can do that. Whoever runs it needs their git
  sign-in for the company host to work without a prompt.
- **Validation:** Tried against a bare repository standing in for the company host: first push, a
  second run, `--where`, and a clone of the mirror that tracks it. Not tried against a real company host.
