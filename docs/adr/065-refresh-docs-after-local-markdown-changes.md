# local-065: Refresh Docs after local Markdown changes

## Status

accepted

- **Date:** 2026-11-28
- **Decision:** Have ds-next record the versions of the Markdown files it reads into each published site. While either Docs reader is open, compare the site with the registered checkouts in the background.
- **Consequences:** Uncommitted saves and newly created files reach the reader, search and Ask Docs together. Saves during a build are picked up by the next check. Closing the reader stops the periodic checks.
