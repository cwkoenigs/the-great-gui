# local-079: Keep the live deployment out of the checkout

## Status

accepted

- **Date:** 2026-12-08
- **Context:** The five-minute production check (local-067) rewrote a table in `docs/infra/<environment>.md` whenever the deployment changed. The page is tracked, so every deployment left the checkout with an uncommitted change, and committing it made a new commit, which on a branch that deploys is a new deployment. When a check was paused or removed, the page went on showing its last table as the record.
- **Decision:** A production check saves what it verified in the local Docs cache only (local-068) and never edits the page. Setup writes the page once: a **Live deployment** section with the hostname-bound markers and nothing between them, and it clears a table an earlier version left there. The snapshot a person takes by hand, without `--production`, is unchanged. Removing a scheduled command also forgets its pause, so a check enabled again for the same repository starts loaded.
- **Consequences:** The checkout stays as committed after a deploy. The Infra Details page no longer lists the deployment ID, branch, ready time or author; the overview shows the live commit, the check time and what changed. A page from an earlier version keeps its old table until its lines are deleted, and each check says so. Numbers 077 and 078 are taken by work not yet committed when this was written.
