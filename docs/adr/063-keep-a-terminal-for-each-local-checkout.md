# local-063: Keep a terminal for each local checkout

## Status

accepted

- **Date:** 2026-11-28
- **Decision:** The Terminal tab in Repositories opens a login shell in the checkout resolved by the repository registry. Retain sessions by local checkout path for the lifetime of the app.
- **Consequences:** Selecting another repo switches to its session. A relocated checkout starts its own shell. A missing checkout offers registration.
