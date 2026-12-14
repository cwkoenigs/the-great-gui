# local-066: Read environment details from the repository

## Status

accepted

- **Date:** 2026-11-28
- **Decision:** Offer Infra Details for registered projects that have environment pages in `docs/infra/`. Use the existing Markdown reader and source index.
- **Consequences:** Each project chooses its environments and relevant fields. Deployment records identify a provider-reported release and may be refreshed independently of the local checkout’s Git revision.
