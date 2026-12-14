# local-068: Show the last verified production commit on the Docs overview

## Status

accepted

- **Date:** 2026-11-29
- **Decision:** After a successful production check, save the deployed SHA and check time together in the local Docs cache. Identify the check by its checkout page and deployment hostname.
- **Consequences:** The overview can show a new check time even when the Markdown stays the same. The latest successful result survives failed checks and Docs rebuilds.
