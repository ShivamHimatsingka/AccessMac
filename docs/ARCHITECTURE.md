# Architecture

## Technology decisions
* **Swift + SwiftUI, AppKit where needed.** The datasheet grid, code editor and PDF preview are AppKit (`NSTableView`, `NSTextView`, `PDFView`) because SwiftUI cannot deliver Access-grade grids/editing performance. Ribbon, navigation pane, designers and dialogs are SwiftUI.
* **SQLite via the system `libsqlite3`** through a ~150-line wrapper (`SQLiteDB`) instead of GRDB. Rationale: zero third-party dependencies, offline build, full control of pragmas (WAL, foreign keys), and the app only needs prepared statements, transactions and typed values. GRDB can be swapped in behind `SQLiteDB` if migrations/observation are needed later.
* **JavaScriptCore** for scripting: built into macOS, no runtime to ship, and a fresh `JSContext` has no file/network/process access, which makes sandboxing straightforward.
* **Jackcess** (Java, via `tools/AccessBridge.jar`) for reading and writing Microsoft Access `.mdb`/`.accdb`, isolated in `AccessBridge.swift` so it never affects the native format. The bridge speaks a simple line protocol (JSON schema out, escaped TSV rows out, TSV spec in). **mdbtools** remains as an optional data-only fallback and as an independent reader used in tests.
* Not Electron. Apple Silicon is built and tested; Intel is expected to work (pure Swift/system frameworks) but has not been built here.

## Storage: the Access file is the database
The document is a Microsoft Access file (`.accdb` Access 2016 format, or `.mdb` Access 2000). `AccessDocument` owns it:
* **open** → Jackcess reads schema + rows into a private SQLite *working engine* in `~/Library/Caches/AccessMac/Working/<hash>/` (fast SQL, constraints, transactions) and restores app data from the file.
* **save** (autosave ~2 s after an edit, ⌘S, close, quit) → `VACUUM INTO` takes a consistent snapshot, the whole database is written to a staged file, then atomically replaces the Access file. A failed save never leaves a half-written file.
* **close** → final save, working copy deleted. At rest only the Access file exists.
* **crash** → the working copy is newer than the file; next open offers recovery.
What goes where inside the Access file: tables/columns/types/PKs/AutoNumber/indexes/relationships (+cascade flags)/field descriptions/Required are **native Access structures**. Everything Access can't express — forms, reports, macros, scripts, saved queries (JSON), per-field validation/default/format/calculated-field definitions, table folders, relationship layout — is stored in hidden `USysMxFields/Tables/Objects/Layout/Info` tables (`USys` is Access's prefix for hidden user system tables). Real Access ignores them; this app restores them.
Files that came from real Access and contain queries/forms/reports/macros/VBA are detected; the app offers a converted copy rather than silently destroying those objects on save.

## Crash safety
WAL journal + `synchronous=NORMAL`; every multi-statement change (schema rebuild, import, paste, macro loops…) runs in a transaction and rolls back on error. The working engine handles schema changes SQLite can't `ALTER` by create-copy-drop-rename inside one transaction. (Schema changes that SQLite can't `ALTER` are done by create-copy-drop-rename inside one transaction with foreign-key checking. Covered by `testCrashDoesNotCorruptUncommittedTransaction`, `testImportFailsAtomically`, `testRelationshipRejectedWhenDataOrphaned`.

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
