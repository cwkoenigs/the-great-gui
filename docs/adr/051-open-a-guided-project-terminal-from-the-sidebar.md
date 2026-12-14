# local-051: Open a guided project terminal from the sidebar

## Status

accepted

- **Date:** 2026-11-25
- **Context:** A person starting a project wants the keyboard-driven ds-next experience and the native preview together, directly from the window.
- **Decision:** New Project opens the local ds-next project guide in an embedded terminal. The guide uses the existing canon widgets and scaffold contract. Submitting answers renders the preview. Only confirming a parent folder from Create project writes the repository.
- **Consequences:** A terminal session survives navigation. Its display messages carry rendered files or a file selection to the native viewer. The terminal owns edits, cancellation and creation.
- **Validation:** An integration test drives the installed ds-next through SwiftTerm, checks file selection and editing, then compares every generated file to the final preview.
