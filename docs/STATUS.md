# Status — what is real, what is approximate, what is missing

Last updated at the end of the first development session. Verified = covered by automated tests (`swift test`, 33 tests, all passing)
or by rendering the running app to PNG and inspecting it.

## Storage & Microsoft Access file compatibility
**The `.accdb`/`.mdb` file is the only user-visible file and the only persistent store** (see ARCHITECTURE.md). The earlier private project format has been removed from the app, the file dialogs, the document types and the tests (SQLite remains only as an internal working engine in a cache folder, and as an optional *import/export interchange* format).

Implemented with the **Access bridge** (`tools/src/AccessBridge.java`, a CLI over the open-source **Jackcess** library, Apache-2.0; needs a JDK; `scripts/setup_access_bridge.sh`; bundled into the `.app`). Opening and saving go through it.

**Verified**
* Automated tests (30 total, all passing): create → populate → close leaves **exactly one file** on disk; reopen restores tables, rows, relationships, forms, reports, macros, scripts, queries, table folders, field descriptions/validation/format/calculated fields and keeps validation enforced; edit → save → reopen; crash after a save is detected and recovered, while the file on disk keeps the last good state; Save As leaves the original untouched; backup copy as `.mdb`; `.accdb`/`.mdb` round trips; failed export leaves no file; non-Access extensions rejected.
* **Independent Microsoft verification:** the Windows 11 VM (Parallels) was used to open an `.mdb` written by the app with **Microsoft's own Jet 4.0 database engine**. It listed all tables, returned correct values (text, currency, dates, Yes/No, nulls), ran a four-table Access-SQL join with GROUP BY/SUM on the 60/400/800-row sample, and reported the relationships with the correct cascade rules (update/delete). This is real Microsoft code reading our file — but it is the *Jet/.mdb* engine; the *ACE/.accdb* engine and Microsoft Access itself were **not** available.
* mdbtools (a third implementation) also reads the files.

**Not verified / limits**
* Opening our files in **Microsoft Access itself** (full product). Microsoft Access is **not installed** in the VM: it requires a paid Microsoft 365/Office licence and Microsoft-account sign-in, which cannot be done on the user's behalf. The ACE engine (needed to test `.accdb` with Microsoft code) is likewise a separate Microsoft download.
* Real-world Access files made by Access: import is tested only on files this app wrote. Files containing Access queries/forms/reports/macros/VBA are detected; those objects are **not read, shown or preserved** (a converted copy is offered). Linked tables, multi-value/attachment fields, composite-key relationships and Access validation/default expressions are not converted.
* Access's own table properties for validation rules/defaults/formats are kept in the app's hidden tables, not as native Access properties, so real Access will not enforce them. (Field description and Required are native.)
* Saves rewrite the whole file (snapshot → staged file → atomic replace). Fine for typical sizes; very large databases will autosave slowly. No multi-user locking (`.laccdb`).
* Only one app instance should open a given file at a time.

## Visual fidelity — much closer, still NOT identical to Access
The UI was reworked against **real Microsoft Access 365** (run in the Parallels Windows VM, driven by `scripts/vm.sh`; measurements in `docs/ACCESS_UI_REFERENCE.md`). Side-by-side renders of the same `.accdb` show matching structure and colours for: window chrome (light title bar/tab strip, Access red accent), tab strip with contextual red tabs and "Tell me what you want to do" search, white rounded ribbon with Access's group names, Navigation Pane, Datasheet (yellow selected column header, grey/yellow row selectors, alternating rows, blue selected band, checkbox glyphs, blue hyperlinks, ▾ sort arrows, "Click to Add" column, record navigator), Table Design (yellow header, Field Properties with General tab), Relationships (white tables with red borders, thin join lines, 1/∞), Query Design (Query Type group, Add Tables side pane).
**Menus** (ribbon dropdowns, right-click menus, Navigation Pane menu, combo boxes) are drawn by a custom Access-style flyout (`AccessMenu.swift`) matched to real captures: white panel, thin border, lavender header bands, red check boxes, large boxed icons in the View menu. Not converted: Form/Report property colour pickers, dialogs' own controls, and the macOS menu bar (macOS requires one; Access has none).
**Start screen / File menu** follow Access's red-rail Home and Backstage layout; a blank database opens with Table1.
**Forms and reports:** auto-generated forms follow Access's Create ▸ Form output (header band, two-column labelled fields, record selector, embedded datasheet of each related table with the link column hidden); Report Layout View follows Access's (header band with date/time, plain column headers, bordered shaded cells). Message boxes use Access's red-bordered dialog.
**Datasheet extras:** Totals row (Sum/Average/Count/Min/Max per column, follows filters), Go To menu, Select All, and sub-datasheets (the ⊞ in the row selector opens the related child rows). **Designers:** Form/Report design views have Access's Property Sheet (Format/Data/Event/Other/All) and Field List panes, section bars and rulers, and a compact control gallery in the ribbon.
**Ribbon parity (checked against real captures):** Home (Totals, Spelling, Go To, Select All, Text Formatting, Zoom with status-bar slider), Table Fields (Add & Delete, Properties, Formatting with Data Type/Format, Field Validation, all editing the selected field's real design), Table Design (Test Validation Rules, Relationships), Query Design (Insert/Delete Columns, Return N, Union, Data Definition, Table Names), Form Design (Header/Footer, Format tab for font/colours/alignment), Relationships (Hide Table, Direct Relationships), Macro Design (collapsible action blocks). Column-header right-click menu (sort, hide/unhide, width, rename, delete). Report Design is a real band designer (select/resize/reorder controls). File ▸ Backstage matches Access 365 (light rail, Recent/Favorites with date modified, full window). Designers have undo/redo and ask to save on close. Saved forms/reports/queries decode tolerantly so older files keep loading.
**Performance/stability fixes:** opening an Access file now uses one Java launch instead of ~10; a crash in table-header cells (AppKit copying a Swift closure) that hit forms with subforms is fixed; window-restoration prompts disabled.
**Still different:** icons are macOS SF Symbols (Access's icons are Microsoft assets) and colourful ones are monochrome; fonts are the system font, not Calibri/Segoe UI; native macOS controls remain in places (pop-up menus in the query grid); no zoom slider, no Links/Queries tabs in Add Tables; the Report designer places controls per column (not free-form), no Format Painter, no Themes, no Dataverse/SharePoint/linked-table features; the script editor, Edit Relationships dialog and import/export/tool sheets still use SwiftUI sheets rather than Access-styled dialogs; the Help tab and "Tell me" search cover commands only; Form/Report designers and dialogs were **not** re-skinned or compared (real Access Report Design, File backstage and context menus were never captured); tabbed documents are used (real Access defaults to tabbed too, but the VM database opened in overlapping-window mode). Dark mode untested. Fidelity is judged by eye on side-by-side images, not by an automated pixel diff.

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
* No Layout View engine, no Access-style Report band designer, no charts, no Access query/form/report/VBA import (listed above).
* Only arm64 was built and run. No universal binary, signing or notarization (ad-hoc codesign only).
* The preview PDF pane did not appear in my window snapshot (the snapshot method doesn't capture PDFKit layers); PDF generation itself is tested.

## Design deviations
* Access file support depends on an external Java runtime (not bundled).
* SQLite wrapper instead of GRDB (see ARCHITECTURE.md).
* Project is a single SQLite file, not a directory package.

## Access SQL dialect (functional parity pass)
* `AccessSQL` translates Jet/ACE SQL to SQLite: `[names]`, `Table!Field`, `#dates#`, `True/False`, `Like "A*"` wildcards, `SELECT TOP n`, `DISTINCTROW`,
  `Mod`, `\`, `&`, `Date()/Now()/Time()`; an unknown `[name]` becomes a parameter prompt. Field validation rules may omit the field name (`>=0 And <=120`).
* `AccessFunctions` registers ~90 VBA/Access functions on every connection: IIf, Nz, Switch, Choose, Format, Left/Right/Mid/InStr…, DateAdd/DateDiff/DatePart,
  Year/Month/Day…, CInt/CDbl/CStr/Val…, DLookup/DCount/DSum/DAvg/DMax/DMin/DFirst/DLast.
* Applied to: query design + SQL view + saved queries, validation rules, default values, form calculated controls and form validation.
* `AccessDDL`: CREATE TABLE with Access types (TEXT(n), MEMO, LONG, COUNTER, CURRENCY, YESNO, DATETIME…), PRIMARY KEY / UNIQUE / FOREIGN KEY constraints
  (relationships are created), ALTER TABLE ADD / DROP / ALTER COLUMN, DROP TABLE, CREATE [UNIQUE] INDEX, DROP INDEX — all through the Project API.
* `AccessCrosstab`: `TRANSFORM agg SELECT … GROUP BY … PIVOT col [IN (…)]` expands into conditional aggregates (pivot values read at run time), parameters supported.
* `&` is null-safe (Null → "", whole numbers print without `.0`); aggregates First, Last, StDev, StDevP, Var, VarP and Partition() are registered.
* `[Forms]![Name]![Control]` (also `Forms!Name!Control.Value`) in queries resolves against open forms (prompts/errors if the form is not open) and in form calculated controls.
* Known gaps: DROP CONSTRAINT, multi-column CREATE INDEX is not tracked in Design view, `Reports!` / `Me!` / `Screen.` references, `Forms!` refs in the live form
  path are only covered by unit tests of the query side.

## Lookup fields
* A field's **Row Source** (Table Design ▸ Field Properties) turns it into a Lookup: value list `a;b;c`, `Table.Field`, `Table` (first column stored, second shown) or a `SELECT`
  (first column stored, second shown). **Limit To List** rejects other values ("The text you entered isn't an item in the list.").
* Datasheet shows the display text, and clicking a lookup cell opens the list; typing a display text stores the bound value. Properties are saved in the .accdb with the field metadata.
* Not yet: multi-column dropdown widths, Lookup properties imported from a real Access file's field properties, lookups in forms bound to the field.

## Macros
* New actions: OpenTable, Requery, SaveRecord, DeleteRecord, CancelEvent, RunMenuCommand (Save/Undo/Redo/Copy/Paste/Cut/Select All/Refresh/New Record/Delete Record), Beep, QuitAccess, CloseWindow.
* `If` conditions, `RunSQL` and `SetValue` expressions use the Access SQL dialect (`=[Qty]*[Price]`, `Nz`, `IIf`, `Like`, `&`).
* Not yet: SetProperty / GoToControl on live forms, data macros (table events), embedded macros stored on form events by Access itself.

## Gap-closing pass (functional)
* **Forms:** conditional formatting (Format ▸ Conditional Formatting, Access expressions), events OnCurrent/BeforeInsert/AfterInsert/OnDelete/AfterDelete (CancelEvent cancels), SetProperty (Visible/Enabled/Caption/ForeColor/BackColor) and GoToControl macro actions, **Split Form** default view, number formats.
* **Tables:** data macros (BeforeChange, BeforeDelete, AfterInsert, AfterUpdate, AfterDelete; SetField/RaiseError; transactional), Lookup fields, Input Mask + Caption, linked tables (CSV/TSV/Excel/XML/JSON/SQLite: read-only, refreshable, convertible).
* **Reports:** Group On intervals, Sort Descending, Hide Details, page break after group.
* **Application:** startup form + AutoExec macro (⇧ bypasses), Startup Options, Filter by Form, Access syntax in datasheet filters, XML/HTML export, XML import, datasheet shortcuts (⌘; date, ⇧⌘; time, ⌘' copy above, ⌘+ new, ⌘− delete, F2 edit).
* **Added after that:** VBA subset (transpiled to the sandboxed script engine, Create ▸ Visual Basic), free-form report controls (labels, text boxes with expressions, lines, rectangles in header/footer), Freeze Fields in the datasheet, app-level database password (labelled: not encryption), two-level report grouping, Row Height.
* **Verified by hand:** startup form + AutoExec macro, conditional formatting (red fill on UnitPrice > 50), BeforeUpdate + CancelEvent (edit reverts), Filter by Form, Split Form, data-macro editor, frozen columns (layout).
* **Still missing:** true file encryption (not possible without breaking .accdb compatibility), running sums, report themes, a drag-and-drop free-form report designer, VBA classes/ADO/forms object model, SetProperty on every control property.
* Verified by hand in the installed app: Filter by Form, data-macro editor, Split Form (selecting a datasheet row moves the form to that record).
* Policy: icons are drawn in-house (`AccessIcons.swift`); Microsoft's icon artwork is not copied or extracted.

## Round 3
* Datasheet **conditional formatting** (Home ▸ Text Formatting ▸ Conditional Formatting): per-table rules saved in the database, evaluated by SQLite; **Linked Table Manager** dialog; report **running sums**; VBA banner in the module editor.
* Hand-verified: VBA module run (consent prompt, execution), datasheet conditional formatting render, Linked Table Manager (Refresh All), link indicator in the Navigation Pane.

## Round 4
* **File ▸ Print / Print Preview** (⌘P / ⇧⌘P) for tables, queries (via a temp view), forms and reports; Backstage Print page.
* **Insert Field** in the datasheet column menu; **Attachment fields** (Attach File…, Save Attachment As…, Remove; double-click to attach; stored as name + bytes in the Access file and round-tripped).

## Round 5
* **Query ▸ Parameters** dialog (declared types Text/Number/Date-Time/Yes-No; prompted values are validated and dates understood); **hyperlink** fields (`display#address#` format, ⌘-click or context menu opens http/mailto/file links); form **PageUp/PageDown** record navigation.
* Hand-verified: Query Parameters sheet.

## Round 6
* Free-form report controls can be **dragged, resized (corner handle) and deleted (context menu)** directly in the report's Layout view; hand-verified by dragging a label.

## Rounds 7–11
* Datasheet **layout persistence** (widths, hidden/frozen fields, row height, sort saved in the database; hand-verified across quit/reopen).
* **Excel worksheet picker** (import and link; multi-sheet workbooks read correctly).
* **Themes** (Office, Facet, Ion, Retrospect, Slate, Wisp) for forms and reports; form **Data Entry** property.
* Datasheet **Zoom box** (⇧F2) and **Pick Date…** (unit-built, not hand-tested: modal dialogs).
* **Date and custom display formats** (Short/Medium/Long Date, times, Yes/No, picture strings like `dd/mm/yyyy`) for form controls.

## Rounds 12–16
- **Labels**: Avery 5160/5161/5163/5167 and A4 L7160 sheets, `[Field]` templates, skip, preview/print (Create ▸ Reports ▸ Labels).
- **Query wizards**: Find Duplicates and Find Unmatched queries (Create ▸ Queries ▸ Query Wizard menu); saved as SQL queries.
- **Database properties**: title/author/company/comments + compact-on-close, stored in the .accdb (File ▸ Info).
- **Reports**: Narrow/Normal/Wide margin presets and Export HTML (Report Design ▸ Output).
- 75 unit tests (74 run + 1 seed test skipped by default).

## Rounds 17–36 (20 further runs)
Financial functions (Pmt/IPmt/PPmt/FV/PV/NPer/Rate/SLN/SYD/DDB, StrConv, TypeName, VarType) · Navigation Form · Format Painter (form controls) ·
VBA: arrays/ReDim Preserve/multi-dim, Split/Join/UBound, Collection, Scripting.Dictionary, Err, user Types, ByRef (statement calls), `\` division, `$` suffixes, Debug.Print semantics, On Error GoTo handlers ·
Macro actions CopyObject/DeleteObject/Rename/Delay/SetWarnings/Hourglass/Echo · Export fixed-width text and Rich Text (Word) · SQL `^` power operator, `TOP n PERCENT`, `\` integer division ·
Table properties: table-level validation rule/text and multi-field indexes · Allow Zero Length · Number Field Size (Byte/Integer/Long Integer, round-trips through .accdb) ·
Report page header/footer text tokens · Paste Append · Save Object As · control events (After Update, On Dbl Click) and form Timer Interval/On Timer ·
Datasheet formatting persisted per table (stripes + colour, gridlines, bold, font size) · bug fixes: quoted text default values, input mask/caption lost on reopen ·
Link to another Access database · styled Excel export (header, widths, frozen row, filter, real dates, currency).
Known limits: division by zero in VBA yields Infinity (no runtime error), `GoTo` other than `On Error GoTo`, VBA classes/ADO, true file encryption, Database Splitter (linked tables here are read-only snapshots).
98 tests (97 run + 1 seed test skipped by default).

## Rounds 37–46
- **Database Splitter** (Database Tools ▸ Move Data, Database menu): tables and data move to a new back-end .accdb with relationships; this file keeps forms/reports/queries/macros plus writable linked tables. Edits are written through to the back end on save/close; Refresh pulls changes. "Link to Access Database" links are writable too.
- **VBA**: division by zero raises error 11; general `GoTo`/labels; `Class…End Class` (properties, Class_Initialize, Me, New); Class Module objects and public procedures shared across modules; DAO/ADODB recordsets with AddNew/Edit/Update/Delete; `Forms!Form!Control` read/write; script SQL now uses Access syntax.
- **Find and Replace** dialog: Find Next, Replace, Replace All, Match (any part/whole/start), search direction, Look in field.
- **Hand-testing** found and fixed: tab pages in forms (e.g. Navigation Form) did not switch content; prompt text fields truncated long values; duplicate Close button.
- Still not supported: API declares, GoSub, real file encryption.

## Rounds 47–58
GoSub/Return and ignored `Declare` · Table Analyzer (Database Tools ▸ Analyze Table) · Switchboard Manager (Create ▸ Forms) · Saved Exports (External Data) ·
Relationship Report PDF · report "Page Break Every N rows" · Pass-Through queries · Format(): `;` sections, text pictures (`> < @`), `w`/`ww`/`q`/`y` tokens ·
macro actions CreateRecord/EditRecords/LookUpRecord · Name AutoCorrect (renaming a table or field updates forms, reports, queries, macros and settings that use it) ·
hand-test fixes: form buttons now fill their frame, narrower prompt fields.

## Rounds 59–68 (click-tested)
Found by clicking through the running app and fixed: Table Analyzer and table renames failed on tables with relationships (and renaming a parent table broke its children's foreign keys) ·
the recent-files list showed the same database several times · the Options dialog did nothing.
New: real **Options** dialog (default format/folder, autosave frequency, datasheet defaults, confirmations, script security) · **Database Properties** dialog with Application Title ·
Access DML (`UPDATE…INNER JOIN`, `DELETE *`, `SELECT…INTO`) · `LIKE` classes `[a-c]`, `[!x]`, `#` · report **Hide Duplicates** · control **Locked / ControlTip / Default Value** ·
**Decimal Places** and custom number formats in datasheets · ribbon scroll arrows on narrow windows.
Not click-tested: anything needing a row/cell selection (the background click tool cannot move focus into grid rows) and macOS save panels.

## Rounds 69–78
VBA: Enum, Static, ParamArray, IsMissing, Mid statement, Erase, Public Const, StrComp, `Is Nothing`, Variant arrays · fixed-width text import · report "% of total" column · macro ForEachRecord ·
more Access functions (Str, Oct, Atn, TimeValue, Timer, Environ, `$`-suffix names) · ribbon arrows page by visible width · sheets no longer stack two Close buttons ·
crash recovery only offered when changes were unsaved · wizards default to the open table · Open Read-Only.
