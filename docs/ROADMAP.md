# Roadmap

Milestones from the original brief and where they stand (details in STATUS.md).

| # | Milestone | State |
|---|---|---|
| 1 | Native shell + project management | Done (ribbon, nav pane, tabs, backstage, recent files, `.macdb` + document type) |
| 2 | Engine, table creation, datasheet | Done |
| 3 | Relationships + designer | Done |
| 4 | SQL editor + visual query designer | Done (all 6 query types; crosstab column headings are derived from live data) |
| 5 | Form designer + functional forms | Done (designer, form view, subforms, events); Layout view is approximate |
| 6 | Report designer + PDF | Done for table-style grouped reports; no free-form band designer, no charts yet |
| 7 | Macros | Done |
| 8 | Scripting | Done (JS). No execution timeout/cancel yet |
| 9 | Import/export + DB tools | Done; Access import untested on real files |
| 10 | Testing, polish, packaging | Partial: 25 core tests, app bundle script. No UI test suite, no notarization, no universal binary, no visual-diff tooling |

## Next up
1. Obtain real `.accdb`/`.mdb` fixtures; test and harden the mdbtools importer (types, relationships, memo/OLE columns).
2. Visual-fidelity pass against reference screenshots (spacing, icon set, ribbon metrics, dialog layouts) with a screenshot-diff harness. A `--snapshot <png>` launch option already renders the app window to PNG for this.
3. Report designer with free-form bands/controls and charts.
4. UI automation tests (datasheet editing, designers).
5. Script timeouts, query cancellation, undo for designers.
6. Universal binary, signing, notarization, DMG.
