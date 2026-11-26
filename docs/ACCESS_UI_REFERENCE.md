# Microsoft Access 365 UI reference (measured from a real Access instance)

Captured on 2026-11-26 from Microsoft Access (Microsoft 365, Windows 11 ARM, Parallels), opening a `.accdb` written by this app
(title bar read "… (Access 2016) - Access", which also confirms real Access accepts our files). Screenshots are **not** stored in this
repository (Microsoft's UI); only measurements are. Colours were sampled from pixels; logical VM resolution 1488×898 @2x.

> Method: `scripts/vm.sh` drives the Parallels VM's *user session* (`prlctl exec --current-user`: forces the Access window foreground, then sends absolute mouse events/keys) and `prlctl capture` grabs the screen (2× scale). `scripts/crop.py` crops captures. Set `ACCESSMAC_AUTOMATION=1` and use `--open file.accdb --doc <kind:name> --snapshot out.png` to render this app's window for comparison.

## Chrome
| Element | Value |
|---|---|
| Title bar + tab strip + window surround | `#E9E8E0` (Windows 11 Mica tint; neutral-warm light grey) — **no coloured title bar** |
| Title bar content | Access "A" icon, Save, Undo, Redo, customize ▾; title text `<db> : Database- <path> (Access 2016)  -  Access`; dark "Sign in" pill; min/max/close |
| Tab strip | File, Home, Create, External Data, Database Tools, Help, contextual tabs (accent-coloured *text*, not filled), then "Tell me what you want to do" search |
| Selected tab | semibold, 2px accent underline (`#AF2031`-family); text `#242424` |
| Ribbon | white rounded panel (≈6px radius), ≈115px tall, inset ≈8px from window edges; groups separated by 1px `#D1D1D1`; group labels under the buttons, ~11px grey; thin monochrome line icons; disabled = `#A19F9D` |
| Large button | 28–32px icon over two-line label; small button: 16px icon + label |
| Security bar | pale yellow strip under the ribbon (Enable Content) |
| Status bar | `#F5F5F5`; left text ("Ready", "Datasheet View", "Design view.  F6 = Switch panes.  F1 = Help."); right: Num Lock, view buttons (active one highlighted), zoom |

## Navigation Pane
`#F0F0F0`; header = large (≈18px) category title ("Tables" / "All Access Objects"), circular ▾ menu button and `«` collapse; items 12px with coloured object icons; the focused item has a thin dark outline on `#FAFAFA`; default width collapses to a narrow strip (≈105px) and can be dragged wider.

## Document windows
White; 1px accent border `#AF2031`; title strip with icon + name and min/max/close (overlapping-window mode). Workspace behind documents `#F0F0F0`.

## Datasheet view
* Font Calibri 11; row height ≈19px.
* Column header: white, bold-less, each with a small ▾ sort/filter arrow; the header of the **selected column is `#FFE367`**; trailing "Click to Add" column.
* Row selector column `#DFE3E8`; **current row's selector `#FFDC61`**; selected row band `#A5CFEF`; alternating rows `#F4F4F4` / white; gridlines light grey.
* Hyperlinks `#0563C1` underlined; Yes/No shown as checkbox glyph (checked = filled `#005FB8` rounded square with white tick).
* Subdatasheet "+" icons appear in the selector column for tables with relationships.
* Record navigator (bottom): `#E7E8EB`; `Record: |◀ ◀ [ 1 of 60 ] ▶ ▶| ▶*  [ No Filter ]  [ Search ]` with white boxed fields.

## Table Design view
Grid with row selector (`#DFE3E8`, key icon on PK), columns **Field Name** (header `#FFE367` when selected) / **Data Type** / **Description (Optional)**; the active field cell is inverted (black/white). Below: centred "Field Properties" caption, "General | Lookup" tabs, a boxed two-column property table (Field Size, New Values, Format, Caption, Indexed, Text Align…), and a help paragraph at right ("A field name can be up to 64 characters long…").
Ribbon: Views | Tools (Primary Key, Builder, Test Validation Rules, Insert Rows, Delete Rows, Modify Lookups) | Show/Hide (Property Sheet, Indexes) | Field, Record & Table Events | Relationships (Relationships, Object Dependencies).

## Relationships window
Canvas `#EBEFF2`; each table is a white box with a 1.5px `#AF2031` border, plain (non-bold) left-aligned title, small (≈9pt) field list with a key icon on PKs; join lines are thin dark grey with tiny `1` / `∞` markers; selected table gets a `#FFE063` border and the selected field a `#FCC2C4` highlight.
Ribbon (Relationships Design): Tools (Edit Relationships, Clear Layout, Relationship Report) | Relationships (Add Tables, Hide Table, Direct Relationships, All Relationships) | Close.

## Query Design
Ribbon: Results (View, Run) | Query Type (Select, Make Table, Append, Update, Crosstab, Delete; Union, Pass-Through, Data Definition) | Query Setup (Add Tables, Insert/Delete Rows, Builder, Insert/Delete Columns, Return: All) | Show/Hide (Totals, Parameters, Property Sheet, Table Names).
A right-hand **Add Tables** pane (tabs Tables / Links / Queries / All, search box, list, "Add Selected Tables"). Upper pane `#EBEFF2` with a splitter; grid row labels (`Field: Table: Sort: Show: Criteria: or:`) right-aligned ≈11px grey, ≈116px-wide columns, checkbox squares in *Show*.

## Create / External Data / Database Tools ribbons
* **Create:** Templates (Application Parts) | Tables (Table, Table Design, SharePoint Lists) | Queries (Query Wizard, Query Design, SQL Query) | Forms (Form, Form Design, Blank Form; Form Wizard, Navigation, More Forms) | Reports (Report, Report Design, Blank Report; Report Wizard, Labels) | Macros & Code (Macro; Module, Class Module, Visual Basic)
* **External Data:** Import & Link (New Data Source, Saved Imports, Linked Table Manager) | Export (Saved Exports, Dataverse, Excel, Text File, PDF or XPS, Email, Access, Word Merge, More) | Web Linked Lists
* **Database Tools:** Tools (Compact and Repair Database) | Macro (Visual Basic, Run Macro) | Relationships (Relationships, Object Dependencies) | Analyze (Database Documenter, Analyze Performance, Analyze Table) | Move Data (Access Database, SharePoint) | Add-ins
* **Form Design:** Views | Themes (Themes, Colors, Fonts) | Controls gallery | Insert Image / Modern Chart | Header/Footer (Logo, Title, Date and Time) | Tools (Add Existing Fields, Property Sheet, Tab Order, …)

## Notes
* Real Access opens databases created by Jackcess in *Overlapping Windows* mode; databases created by Access default to Tabbed Documents.
* A Parallels window title / first-run "teaching callouts" (red `#AF2031` pop-ups) block input until dismissed.
