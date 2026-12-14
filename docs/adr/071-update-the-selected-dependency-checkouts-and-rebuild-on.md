# local-071: Update the selected dependency checkouts and rebuild on request

## Status

accepted

- **Date:** 2026-11-29
- **Decision:** Keep a separate action in Settings for updating Swift packages, ds-next, ds-code and the Docs renderer. Accept a folder or Git URL for companion tools and repository registration.
- **Consequences:** A URL gets a reusable local working copy. The updater follows the selected Git branches and activates the tool selection after the app builds. Project registration still goes through checkout inspection and review.
