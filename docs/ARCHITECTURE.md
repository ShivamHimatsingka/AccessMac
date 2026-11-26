# Architecture

## Technology decisions
* **Swift + SwiftUI, AppKit where needed.** The datasheet grid, code editor and PDF preview are AppKit (`NSTableView`, `NSTextView`, `PDFView`) because SwiftUI cannot deliver Access-grade grids/editing performance. Ribbon, navigation pane, designers and dialogs are SwiftUI.
* **SQLite via the system `libsqlite3`** through a ~150-line wrapper (`SQLiteDB`) instead of GRDB. Rationale: zero third-party dependencies, offline build, full control of pragmas (WAL, foreign keys), and the app only needs prepared statements, transactions and typed values. GRDB can be swapped in behind `SQLiteDB` if migrations/observation are needed later.
* **JavaScriptCore** for scripting: built into macOS, no runtime to ship, and a fresh `JSContext` has no file/network/process access, which makes sandboxing straightforward.
* **Jackcess** (Java, via `tools/AccessBridge.jar`) for reading and writing Microsoft Access `.mdb`/`.accdb`, isolated in `AccessBridge.swift` so it never affects the native format. The bridge speaks a simple line protocol (JSON schema out, escaped TSV rows out, TSV spec in). **mdbtools** remains as an optional data-only fallback and as an independent reader used in tests.
* Not Electron. Apple Silicon is built and tested; Intel is expected to work (pure Swift/system frameworks) but has not been built here.

## Project file format
A project is **one SQLite file** (`.macdb`): user tables are ordinary SQLite tables; app metadata lives in `_mx_*` tables:
`_mx_fields` (field designs), `_mx_tables`, `_mx_relationships`, `_mx_objects` (queries/forms/reports/macros/scripts as JSON/text + folder + modified), `_mx_layout`, `_mx_history`. `PRAGMA user_version` drives migrations (`Project.migrate`).
A single file is trivially portable/backup-able, and any SQLite tool can read the data. Exporting "SQLite database" strips the metadata.

## Crash safety
WAL journal + `synchronous=NORMAL`; every multi-statement change (schema rebuild, import, paste, macro loops…) runs in a transaction and rolls back on error. Schema changes that SQLite can't `ALTER` are done by create-copy-drop-rename inside one transaction with foreign-key checking. Covered by `testCrashDoesNotCorruptUncommittedTransaction`, `testImportFailsAtomically`, `testRelationshipRejectedWhenDataOrphaned`.

## Modules (AccessKit)
| File | Responsibility |
|---|---|
| `SQLiteDB` | connection, prepared statements, transactions, `DBValue` |
| `Schema` | `FieldDef`/`TableDef`/`Relationship`, DDL generation, `Project` (metadata, create/alter/drop table, relationships, saved objects, migrations) |
| `TableData` | record access for datasheets/forms: paging, filter/sort/search, coercion + validation, friendly constraint errors, find/replace |
| `QueryDesign` | `QueryDef` → SQL generator (select/append/update/delete/make-table/crosstab, joins, totals, parameters), `QueryRunner`, history, validate, explain |
| `ImportExport` | CSV/TSV/JSON/XLSX/SQLite, type detection, Access (mdbtools) |
| `Tools` | backup/restore, compact, integrity, stats, indexes, duplicates, docs, dependencies |
| `Macro` | macro model + interpreter against a `MacroHost` protocol |
| `Scripting` | JavaScript runtime, permissions, consent hook |
| `FormReport` | form/report models, auto-generation, templates, report layout + PDF renderer |
| `SampleDatabase` | realistic seed project |

## Modules (AccessMac)
`AppState` (documents, commands, `MacroHost`) · `Ribbon`/`Commands` (ribbon definitions + dispatch) · `NavPane` · `ContentView` (shell, tabs, backstage, status bar) · `Grid`/`Datasheet` · `TableDesign` · `QueryDesign`/`CodeEditor` · `Relationships` · `FormRuntime`/`FormViews` · `ReportView` · `MacroEditor` (macro + script editors) · `Sheets` (dialogs).
Each open document registers closures on a `DocController` (save/run/undo/perform) so the ribbon, Quick Access bar and menus drive whichever document is active.

## Security model for scripts
No script runs without a native consent prompt listing requested permissions (`// @permissions read, write, ui`). The JS context exposes only `db`, `app`, `console`. `db.query` is read-only unless `write` is granted; `ATTACH`/`load_extension` are rejected. See `testScriptingSandboxAndConsent`.
