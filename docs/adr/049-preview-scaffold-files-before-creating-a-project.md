# local-049: Preview scaffold files before creating a project

## Status

accepted

- **Date:** 2026-11-24
- **Context:** A person choosing a project scaffold wants to inspect the generated files with their own answers before building the repository.
- **Decision:** The Scaffolds screen loads the accepted catalog and its questions from ds-next. It sends the selected scaffold identity and answers to `ds-next new --json --preview` and displays the returned paths and text. The create operation and the preview share the ds-next renderer.
- **Consequences:** Preview works without choosing a destination. Editing an answer or choosing another scaffold hides the preceding result immediately. A Mac needs the preview-capable ds-next installed.
- **Validation:** The model tests cover stale previews and file selection. The ds-next contract test compares a preview with the files written by a real create.
