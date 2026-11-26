# Status — what is real, what is approximate, what is missing

Last updated at the end of the first development session. Verified = covered by automated tests (`swift test`, 28 tests, all passing)
or by rendering the running app to PNG and inspecting it.

## Microsoft Access file compatibility
Implemented through the **Access bridge** (`tools/src/AccessBridge.java`, a small CLI over the open-source **Jackcess** library, Apache-2.0) driven from Swift (`AccessBridge.swift`). It needs a Java runtime (`brew install openjdk`) and the jar (`scripts/setup_access_bridge.sh`, which downloads Jackcess from Maven Central; the jars are not committed). `build_app.sh` bundles it into the `.app`.

**Reads** `.mdb` and `.accdb`: tables, column types, primary keys, AutoNumber, required flags, secondary/unique indexes, relationships (integrity + cascade flags) and all rows. Result is a new native `.macdb` project; the Access file is never modified.
**Writes** a *new* `.accdb` (Access 2016 format) or `.mdb` (Access 2000 format) from a project: tables, data, keys, AutoNumber, indexes, relationships. There is no in-place editing of an existing Access file.

Verified by tests (`testAccessAccdbRoundTrip`, `testAccessMdbRoundTrip`, `testAccessExportFailureLeavesNoFile`): export the multi-table sample → check an *independent* reader (mdbtools) lists the same tables and row counts → import back → compare table/row counts, field types, keys, values (text with newlines/tabs, dates, currency, booleans, nulls), relationships and cascade flags, enforced integrity after import, and AutoNumber continuation.

**Not verified:** opening the written files in real Microsoft Access (not installed here). Jackcess is a widely used library that targets Access compatibility, and mdbtools reads our output, but treat Access opening as untested. Importing *real-world* Access files (as opposed to files we wrote) is also untested — none was available; expect edge cases (system tables, linked tables, multi-value/attachment fields, composite keys).
**Limits:** queries, forms, reports, macros and VBA are neither read nor written (different object model; they stay in `.macdb`). Multi-column relationships are skipped with a warning on import. Validation rules, default values, descriptions and display formats are not carried (different expression language). Decimal exports as Double; Big Integer as Numeric(28,0); Attachment as OLE; Calculated fields are omitted. Without a JDK the app falls back to mdbtools for data-only import and cannot export to Access.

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
* Access file support depends on an external Java runtime (not bundled).
* SQLite wrapper instead of GRDB (see ARCHITECTURE.md).
* Project is a single SQLite file, not a directory package.
