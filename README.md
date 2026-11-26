# AccessMac — a native macOS database application builder inspired by Microsoft Access

Swift / SwiftUI / AppKit, SQLite storage, offline-first, no cloud account.

> **Status: early development (v0.1).** It is a working application with a real engine and 28 passing automated tests,
> but it is *not* a finished Access replacement. Read [docs/STATUS.md](docs/STATUS.md) for exactly what works,
> what is approximate, and what is missing — including Access file compatibility (read + write via Jackcess; not yet verified in real Access).

## Build & run

Requirements: macOS 14+, Xcode 15+ / Swift 5.9+. For Access `.mdb`/`.accdb` read/write: `brew install openjdk` then `./scripts/setup_access_bridge.sh` (optional `brew install mdbtools` as a data-only fallback).

```bash
swift test                      # 28 tests (core engine + Access round trips)
./scripts/build_app.sh release  # produces build/AccessMac.app
open build/AccessMac.app
```

File ▸ **New Sample Database…** creates a multi-table sample (customers/orders/products) with relationships,
queries, forms (incl. parent/child subform), a report, a macro and a script.

## What's in it

| Area | Implementation |
|---|---|
| Shell | Access-style title/Quick Access bar, tabbed Ribbon with contextual tabs, Navigation Pane (categories, search, sort, folders, drag-to-folder, context menus), tabbed documents, status bar, File/Backstage |
| Tables | Datasheet (AppKit `NSTableView`: inline edit, multi-select, resize/reorder, sort, filter by selection / advanced, search, copy/paste, lazy chunk loading), Table Design view with property sheet |
| Fields | Short/Long Text, Integer, Big Integer, Decimal, Currency, Single, Double, Date/Time, Yes/No, AutoNumber, OLE/Attachment (BLOB), Hyperlink, Calculated (generated column); required/unique/indexed/default/validation rule+text/format |
| Relationships | Visual canvas, drag field→field, 1:1 / 1:many, many-to-many via junction wizard, referential integrity, cascade update/delete — enforced with real SQLite `FOREIGN KEY`s |
| Queries | Visual designer (tables, joins, grid, sort, criteria/OR, totals, calculated columns, parameters) for Select / Append / Update / Delete / Make Table / Crosstab; SQL view with highlighting, autocomplete, error underline, history, query plan |
| Forms | Drag/drop designer, field list, property sheet, align/size/order, tab order, templates, Form View with live binding, validation, subforms (parent-child), event→macro/script |
| Reports | Grouping, sorting, aggregates, conditional formatting, page numbers/date, pagination, PDF export, print preview, printing |
| Automation | Visual macro builder (If/Else, Loop, error handling, SQL, import/export, open form/report…) |
| Scripting | JavaScript (JavaScriptCore), no file/network APIs, permission-gated, user consent every run |
| Import/Export | CSV, TSV, XLSX, JSON, SQLite (schema + relationships preserved) with preview, type detection, append/new-table; Microsoft Access `.mdb`/`.accdb` import (schema, data, keys, indexes, relationships) and **export to a new `.accdb`/`.mdb`** via Jackcess — see STATUS.md for limits |
| Tools | Backup/restore (verified), compact & repair, integrity check, index manager, duplicate finder, find & replace, documenter, dependencies, statistics, query performance analyzer |

## Project layout

```
Sources/AccessKit   engine library (no UI): SQLite wrapper, schema/relationships, data access, queries,
                    import/export, macros, scripting, form/report models, PDF reports, tools
Sources/AccessMac   SwiftUI/AppKit application
Tests/AccessKitTests
docs/               ARCHITECTURE.md, ROADMAP.md, STATUS.md
```

Docs: [Architecture](docs/ARCHITECTURE.md) · [Roadmap](docs/ROADMAP.md) · [Status](docs/STATUS.md)
