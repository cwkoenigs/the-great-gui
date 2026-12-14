# local-056: Run curation skills in the selected repository

## Status

accepted

- **Date:** 2026-11-26
- **Decision:** Each action opens a ds-next conversation rooted in the selected Git checkout. Capture and decision actions collect the subject. Flush shows the pending drafts and waits for input. The conversation uses the existing skill dispatcher and tool approvals.
- **Validation:** The native replay exercises each primary action and its return path in a disposable repository. Dispatcher tests cover the selected skill, context, empty drafts and cancellation.
