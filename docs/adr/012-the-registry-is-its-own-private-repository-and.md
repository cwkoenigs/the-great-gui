# local-012: The registry is its own private repository, and every add is a commit

## Status

accepted

- **Date:** 2026-11-09
- **Context:** The registry lives in `~/.great-gui`, outside the app repo, and has to reach the work Mac.
- **Decision:** `~/.great-gui` is a git repository pushed to the private `cwkoenigs/great-gui-registry`
  (chosen name and visibility). When the folder is a repository, the writer commits `add NAME` after a
  successful add; it never pushes. Secrets are never in the file, only their names.
- **Consequences:** The work Mac clones the registry to `~/.great-gui` before first launch; otherwise the
  app writes its example there and the clone would conflict. History and the signing file stay out of it.
