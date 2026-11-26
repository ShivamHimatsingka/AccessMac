# Roadmap

Milestones from the original brief and where they stand (details in STATUS.md).

| # | Milestone | State |
|---|---|---|
| 1 | Native shell + document management | Done (ribbon, nav pane, tabs, backstage, recent files; the Access file is the document: autosave, recovery, Save As, backup) |
| 2 | Engine, table creation, datasheet | Done |
| 3 | Relationships + designer | Done |
| 4 | SQL editor + visual query designer | Done (all 6 query types; crosstab column headings are derived from live data) |
| 5 | Form designer + functional forms | Done (designer, form view, subforms, events); Layout view is approximate |
| 6 | Report designer + PDF | Done for table-style grouped reports; no free-form band designer, no charts yet |
| 7 | Macros | Done |
| 8 | Scripting | Done (JS). No execution timeout/cancel yet |
| 9 | Import/export + DB tools | Done; Access read+write via Jackcess verified by round-trip tests, not yet in real Access |
| 10 | Testing, polish, packaging | Partial: 30 tests, app bundle script. No UI test suite, no notarization, no universal binary, no visual-diff tooling |

## Next up
0. Install Microsoft Access in the Parallels VM with a real licence, capture reference screenshots (`scripts/capture_vm_reference.sh`) and run the visual-fidelity pass; verify `.accdb` files open in Access.
1. Verify written files open in real Microsoft Access; obtain real-world `.accdb`/`.mdb` fixtures and harden import (system/linked tables, composite keys, attachments, validation rules/defaults).
2. Visual-fidelity pass against reference screenshots (spacing, icon set, ribbon metrics, dialog layouts) with a screenshot-diff harness. A `--snapshot <png>` launch option already renders the app window to PNG for this.
3. Report designer with free-form bands/controls and charts.
4. UI automation tests (datasheet editing, designers).
5. Script timeouts, query cancellation, undo for designers.
6. Universal binary, signing, notarization, DMG.
