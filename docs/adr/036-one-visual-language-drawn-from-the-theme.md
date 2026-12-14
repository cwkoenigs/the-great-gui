# local-036: One visual language, drawn from the theme

## Status

accepted

- **Date:** 2026-11-13
- **Context:** The window showed three styles at once under Paper and Ink: the theme's square ink buttons
  and pills, the system's blue selection and sidebar icons, glass Run and Stop, rounded sheets and grouped
  forms. Secrets, History and Tools squeezed their rows into a 320-point column beside a wide help panel,
  with names cut and buttons off the edge. Clark: "it just feels blah", and of committing to the theme,
  "ok I commit".
- **Decision:** Everything the app draws comes from `Palette` and a new `Modern/Kit.swift`: row selection
  (`selected`), fields (`fieldBox`, `LabeledField`, `formSection`), sheets (`SheetFrame`), full-width
  screens with their table rows (`Screen`, `HeaderRow`, `tableRow`), tabs (`Tabs`), the status chip
  (`chip`), row actions, notes and empty states. The window is two columns: the sidebar, and beside it
  either the command list with the detail or one full-width screen; Tools, Secrets and History are such
  screens, with their how-to behind a "?". Run, Stop and Edit sit beside the command's name as the
  theme's buttons; the toolbar holds only the search field. Sheets scroll inside a fixed frame with their
  actions always in view, and labels sit above left-aligned fields. Settings is drawn in the theme and
  follows its own Appearance. Three small touches Clark was offered and took by saying go: the two pixel
  animals on empty screens and in a new About sheet; a band of the accent colour that crosses the status
  chip while a run is going; a mark on each row of the list for how its last run ended.
- **Consequences:** The system's `Table`, grouped `Form`, segmented picker and list selection are no
  longer used; column sorting and resizing go with `Table`. ↑, ↓ and Return in the list are handled by
  the app. A team command in the group `team` shows one pill, not two. The system still draws the window
  frame, the sidebar's material, menus, pop-up buttons, switches and the search field. glass remains only
  inside `Palette`, for ds-next's buttons and panels. local-013 and local-030's "toolbar buttons stay the
  system's" no longer hold. The Paper and Ink colours and the ink button's sizes are still unchecked against
  the theme's stylesheet, which is on the work Mac.
- **Validation:** Every screen and sheet opened in a scratch bundle and looked at: commands, a run in
  progress, Tools, Secrets, History, the command form, the copy of a team command, Settings, About, in
  Paper and Ink light and dark and in ds-next light. `make snapshot` draws seven of them off screen.
