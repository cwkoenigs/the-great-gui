# local-064: Read repository Markdown in the shared Docs reader

## Status

accepted

- **Date:** 2026-11-28
- **Decision:** Opening a Markdown file in a repository’s Docs tab displays its Docusaurus page there. Resolve the page from the published source index using the registry name and full relative file path.
- **Consequences:** Nested files with the same name open independently. The repository reader shares the local site, theme and refresh cycle with Library → Docs and keeps its own navigation.
