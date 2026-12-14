# local-052: Edit project files and reusable scaffold templates in the preview

## Status

accepted

- **Date:** 2026-11-26
- **Context:** A person reviewing a scaffold may want to customize one project or change what future projects start with.
- **Decision:** Offer an explicit action for each scope in both file viewers. Project edits use the rendered text and are part of the first commit when ds-next creates the project. The template editor loads the raw source, including placeholders. Saving it through ds-next updates the local canon checkout and its scaffold identity.
- **Consequences:** The GUI checks edits against the reviewed file. An intervening change requires review before creation. The terminal and its native editor exchange the reviewed edits through a private directory for that session. Publishing a reusable change uses the canon’s existing Git workflow.
- **Validation:** Editor tests cover draft retention and save destinations. Local integration tests exercise project creation and template substitution in a disposable canon checkout.
