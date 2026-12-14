# local-070: Summarize the verified deployment range in Docs

## Status

accepted

- **Date:** 2026-11-29
- **Decision:** Show a short summary beneath the live commit. Use the two recorded production SHAs to count changed files and select commit titles from the local Git history.
- **Consequences:** A rollback describes the changes removed. A successful check can still display the live commit subject when the full range is unavailable. The summary and the live commit travel in the same check result.
