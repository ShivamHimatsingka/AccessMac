# Status — what is real, what is approximate, what is missing

Last updated at the end of the first development session. Verified = covered by automated tests (`swift test`, 25 tests, all passing)
or by rendering the running app to PNG and inspecting it.

## Microsoft Access file compatibility  ⚠️
The brief asks the app to read **and write** Access files. **That is not achieved.**
* **Reading `.mdb`/`.accdb`:** implemented as a *conversion import* of **table data only**, by shelling out to `mdbtools` (`brew install mdbtools`). Types are re-detected from the data (not from Access's schema); relationships, queries, forms, reports, macros and VBA are **not** imported. **This has never been run against a real Access file** — none was available on the machine and a public fixture could not be fetched. Only the failure path (invalid file → clean error, project untouched) is tested. Treat it as unverified.
* **Writing `.mdb`/`.accdb`:** **not implemented.** The Jet/ACE formats are proprietary and undocumented; no maintained open-source writer exists (mdbtools is essentially read-only). Realistic options: export to CSV/XLSX/SQLite and import into Access, or go through an ODBC/ACE driver on Windows. The native format is `.macdb` (SQLite).
* Microsoft Access is not installed here, so REA (reverse-engineering tool) had nothing to analyse; no proprietary format work was attempted.

## Visual fidelity ⚠️
Layout and workflow follow Access (maroon title bar + Quick Access toolbar, File + tabs ribbon with contextual tabs, grouped ribbon commands with large/small buttons, Navigation Pane with categories and search, tabbed documents, datasheet with row selectors and `✱` new row, record navigator, status bar with view buttons, Table/Query/Form/Report/Relationship designers).
It is **not pixel-accurate**. It was built from knowledge of Access, **not** from a screenshot reference gallery or automated screenshot comparison (not done). Icons are SF Symbols (Microsoft's icons are proprietary); fonts are the macOS system font; colours/metrics are approximations. Dark mode is untested.

## Verified working (tests and/or inspected in the running app)
Database create/open/reopen · all 15 field types · required/unique/default/validation/index · record insert/edit/delete with friendly errors · relationships with enforced referential integrity, cascade update/delete, rejection of relationships that existing data violates · table rebuild preserving data and FKs · visual query → SQL for select/append/update/delete/make-table/crosstab, joins, totals, parameters · SQL validation/history/plan · form binding persistence · reports (grouping/aggregates/conditional colour/pagination/PDF) · CSV/TSV/JSON/XLSX/SQLite round trips (schema + relationships preserved for SQLite) · atomic failed imports · backup/restore with integrity check and rejection of corrupt backups · uncommitted-transaction crash behaviour · macros (If/Else, loops, error handling, SQL, stop) · script sandbox/permissions/consent · 50k-row table paging.
Rendered and inspected in the app: datasheet, Table Design view, relationship designer, query designer, form view with live data and a filtered subform, report designer pane.

## Implemented but only lightly exercised
The UI interaction paths (clicking through ribbon commands, typing in cells, drag & drop between designers, paste, import wizard, dialogs) compile and the views render, but there is **no UI automation**; expect bugs. Not manually exercised in this session: Table Design editing/save (view only was rendered), SQL editor autocomplete, macro editor, script editor consent dialog, form designer drag/resize, report Print/PDF buttons, import wizard, backstage, undo/redo of datasheet edits.

## Not implemented / known gaps
* Report **charts**; free-form report band designer (reports are configured by column/group/total settings; "Design View" shows a band schematic).
* Form **Layout View** is the design canvas showing live data (not Access's resize-in-place layout engine); Continuous Forms rendering is read-mostly; Tab Control pages are assigned with each control's "Tab Page" property.
* Datasheet: no "Totals" row, no column hide/freeze, no per-column format popup (formats are set in Table Design). Lookup fields/wizard not implemented. Multi-value and attachment fields store a single BLOB.
* Navigation Pane: only the "Object Type" grouping (plus user folders); no "Tables and Related Views".
* Scripts have no execution time limit; queries can't be cancelled.
* Undo/redo: datasheet cell edits only (+ text editors). Designers have no undo stack.
* Preferences are minimal.
* Only arm64 was built and run. No universal binary, signing or notarization (ad-hoc codesign only).
* The preview PDF pane did not appear in my window snapshot (the snapshot method doesn't capture PDFKit layers); PDF generation itself is tested.

## Design deviations
* SQLite wrapper instead of GRDB (see ARCHITECTURE.md).
* Project is a single SQLite file, not a directory package.
