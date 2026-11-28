import XCTest
import PDFKit
@testable import AccessKit

final class AccessKitTests: XCTestCase {
    var dir: URL!
    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("accesskit-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }
    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: dir) }

    func newProject(_ n: String = "test.sqlite") throws -> Project { try Project(url: dir.appendingPathComponent(n)) }

    /// Customers 1—∞ Orders 1—∞ OrderLines, with thousands of rows.
    func seedSales(_ p: Project, customers: Int = 200, orders: Int = 2000) throws {
        try p.createTable(TableDef(name: "Customers", fields: [
            FieldDef(name: "CustomerID", type: .autoNumber, isPrimaryKey: true),
            FieldDef(name: "Name", type: .shortText, required: true),
            FieldDef(name: "Email", type: .shortText, unique: true),
            FieldDef(name: "Country", type: .shortText, defaultValue: "'US'")]))
        try p.createTable(TableDef(name: "Orders", fields: [
            FieldDef(name: "OrderID", type: .autoNumber, isPrimaryKey: true),
            FieldDef(name: "CustomerID", type: .integer, required: true, indexed: true),
            FieldDef(name: "OrderDate", type: .dateTime),
            FieldDef(name: "Total", type: .currency, validationRule: "Total >= 0", validationText: "Total must not be negative.")]))
        try p.addRelationship(Relationship(parentTable: "Customers", parentField: "CustomerID", childTable: "Orders", childField: "CustomerID", cascadeDelete: false))
        try p.db.transaction {
            for i in 1...customers { try p.db.execute("INSERT INTO Customers(Name,Email,Country) VALUES(?,?,?)", [.text("Customer \(i)"), .text("c\(i)@x.com"), .text(i % 3 == 0 ? "UK" : "US")]) }
            for i in 1...orders { try p.db.execute("INSERT INTO Orders(CustomerID,OrderDate,Total) VALUES(?,?,?)", [.int(Int64(i % customers + 1)), .text("2025-01-\(String(format: "%02d", i % 28 + 1))"), .real(Double(i % 500) + 0.5)]) }
        }
    }

    func testCreateDatabaseAndTable() throws {
        let p = try newProject()
        try p.createTable(TableDef(name: "T", fields: [FieldDef(name: "ID", type: .autoNumber, isPrimaryKey: true), FieldDef(name: "A", type: .shortText)]))
        XCTAssertEqual(try p.tableNames(), ["T"])
        XCTAssertEqual(try p.loadTable("T").fields.map(\.name), ["ID", "A"])
        XCTAssertThrowsError(try p.createTable(TableDef(name: "t", fields: [FieldDef(name: "x", type: .integer)])))   // duplicate (case-insens.)
        XCTAssertThrowsError(try p.createTable(TableDef(name: "Bad", fields: [FieldDef(name: "a", type: .integer), FieldDef(name: "A", type: .integer)])))
        // reopen persists
        let p2 = try Project(url: p.url); XCTAssertEqual(try p2.tableNames(), ["T"])
    }

    func testAllFieldTypesCreate() throws {
        let p = try newProject()
        let fields = FieldType.allCases.enumerated().map { (i, t) -> FieldDef in
            t == .calculated ? FieldDef(name: "Calc", type: t, calculation: "1+1") : FieldDef(name: "F\(i)", type: t) }
        try p.createTable(TableDef(name: "AllTypes", fields: fields))
        let td = try TableData(project: p, table: "AllTypes")
        try td.insert(["F0": "hi", "F2": "5"])
        XCTAssertEqual(try td.fetch().rows.count, 1)
    }

    func testFieldValidationAndErrors() throws {
        let p = try newProject(); try seedSales(p, customers: 3, orders: 3)
        let c = try TableData(project: p, table: "Customers")
        XCTAssertThrowsError(try c.insert(["Email": "a@b.c"]))                        // required Name
        try c.insert(["Name": "Zed", "Email": "z@z.z"])
        XCTAssertThrowsError(try c.insert(["Name": "Zed2", "Email": "z@z.z"])) { XCTAssertTrue("\($0)".contains("duplicate")) }   // unique
        let o = try TableData(project: p, table: "Orders")
        XCTAssertThrowsError(try o.insert(["CustomerID": "1", "Total": "-5"])) { XCTAssertTrue("\($0)".contains("negative")) }   // validation text
        XCTAssertThrowsError(try o.insert(["CustomerID": "abc"]))                      // type
        XCTAssertThrowsError(try o.insert(["CustomerID": "1", "OrderDate": "not a date"]))
        XCTAssertEqual(try p.db.scalar("SELECT Country FROM Customers WHERE Name='Zed'").description, "US")   // default
    }

    func testRecordEditing() throws {
        let p = try newProject(); try seedSales(p, customers: 5, orders: 10)
        let c = try TableData(project: p, table: "Customers")
        let id = try c.insert(["Name": "New", "Email": "n@n.n"])
        try c.update(rowid: id, field: "Name", text: "Renamed")
        XCTAssertEqual(try p.db.scalar("SELECT Name FROM Customers WHERE rowid=?", [.int(id)]).description, "Renamed")
        try c.delete(rowids: [id])
        XCTAssertEqual(try c.count(), 5)
        c.sorts = [SortSpec(field: "Name", ascending: false)]; XCTAssertEqual(try c.fetch().rows.first?[1].description, "Customer 5")
        c.sorts = []; c.search = "Customer 3"; XCTAssertEqual(try c.count(), 1)
        c.search = ""; c.filter = "Country = 'UK'"; XCTAssertEqual(try c.count(), 1)
    }

    func testRelationshipsAndReferentialIntegrity() throws {
        let p = try newProject(); try seedSales(p, customers: 5, orders: 20)
        let rels = try p.relationships(); XCTAssertEqual(rels.count, 1)
        let o = try TableData(project: p, table: "Orders")
        XCTAssertThrowsError(try o.insert(["CustomerID": "999", "Total": "1"]))      // orphan blocked
        XCTAssertThrowsError(try p.db.execute("DELETE FROM Customers WHERE CustomerID=1"))   // restrict
        XCTAssertThrowsError(try p.dropTable("Customers"))
        // switch to cascade delete
        try p.deleteRelationship(id: rels[0].id)
        try p.addRelationship(Relationship(parentTable: "Customers", parentField: "CustomerID", childTable: "Orders", childField: "CustomerID", cascadeUpdate: true, cascadeDelete: true))
        try p.db.execute("DELETE FROM Customers WHERE CustomerID=1")
        XCTAssertEqual(try p.db.scalar("SELECT COUNT(*) FROM Orders WHERE CustomerID=1").intValue, 0)
        try p.db.execute("UPDATE Customers SET CustomerID=500 WHERE CustomerID=2")
        XCTAssertGreaterThan(try p.db.scalar("SELECT COUNT(*) FROM Orders WHERE CustomerID=500").intValue ?? 0, 0)   // cascade update
        XCTAssertEqual(try p.relationships().count, 1)
        // data preserved by table rebuild
        XCTAssertGreaterThan(try o.count(), 0)
    }

    func testRelationshipRejectedWhenDataOrphaned() throws {
        let p = try newProject()
        try p.createTable(TableDef(name: "P", fields: [FieldDef(name: "ID", type: .integer, isPrimaryKey: true)]))
        try p.createTable(TableDef(name: "C", fields: [FieldDef(name: "PID", type: .integer)]))
        try p.db.execute("INSERT INTO C VALUES(42)")
        XCTAssertThrowsError(try p.addRelationship(Relationship(parentTable: "P", parentField: "ID", childTable: "C", childField: "PID")))
        XCTAssertEqual(try p.relationships().count, 0)
        XCTAssertEqual(try p.db.scalar("SELECT COUNT(*) FROM C").intValue, 1)   // data intact after failed attempt
    }

    func testAlterTablePreservesData() throws {
        let p = try newProject(); try seedSales(p, customers: 10, orders: 50)
        var d = try p.loadTable("Customers")
        d.fields[1].name = "FullName"; d.fields.append(FieldDef(name: "Notes", type: .longText))
        try p.alterTable("Customers", to: d, renames: ["Name": "FullName"])
        XCTAssertEqual(try p.db.scalar("SELECT FullName FROM Customers WHERE CustomerID=3").description, "Customer 3")
        XCTAssertEqual(try p.relationships().count, 1)
        XCTAssertThrowsError(try TableData(project: p, table: "Orders").insert(["CustomerID": "77"]))   // FK still enforced
    }

    func testVisualQueryGeneratesAndRuns() throws {
        let p = try newProject(); try seedSales(p)
        var q = QueryDef(); q.tables = ["Customers", "Orders"]
        q.joins = [QueryJoin(leftTable: "Customers", leftField: "CustomerID", rightTable: "Orders", rightField: "CustomerID")]
        q.useGrouping = true
        q.fields = [QueryField(table: "Customers", field: "Country", sort: "ASC"),
                    QueryField(table: "Orders", field: "Total", alias: "Revenue", aggregate: .sum),
                    QueryField(table: "Orders", field: "OrderID", alias: "N", aggregate: .count)]
        let r = try QueryRunner(project: p).run(q)
        XCTAssertEqual(r.rows.count, 2); XCTAssertEqual(r.columns, ["Country", "Revenue", "N"])
        XCTAssertEqual(r.rows.reduce(0) { $0 + ($1[2].intValue ?? 0) }, 2000)
        // criteria + parameter
        var q2 = QueryDef(); q2.tables = ["Customers"]; q2.fields = [QueryField(table: "Customers", field: "Name"), QueryField(table: "Customers", field: "Country", show: false, criteria: "[Which country]")]
        XCTAssertThrowsError(try QueryRunner(project: p).run(q2))
        XCTAssertEqual(try QueryRunner(project: p).run(q2, parameters: ["Which country": "UK"]).rows.count, 66)
        XCTAssertEqual(q2.parameters, ["Which country"])
    }

    func testActionQueries() throws {
        let p = try newProject(); try seedSales(p, customers: 10, orders: 100); let r = QueryRunner(project: p)
        var mk = QueryDef(); mk.type = .makeTable; mk.targetTable = "BigOrders"; mk.tables = ["Orders"]
        mk.fields = [QueryField(table: "Orders", field: "OrderID"), QueryField(table: "Orders", field: "Total", criteria: ">50")]
        _ = try r.run(mk); XCTAssertGreaterThan(try p.db.scalar("SELECT COUNT(*) FROM BigOrders").intValue ?? 0, 0)
        var up = QueryDef(); up.type = .update; up.tables = ["Orders"]
        up.fields = [QueryField(table: "Orders", field: "Total", criteria: ">50")]; up.fields[0].updateTo = "Total * 2"
        XCTAssertGreaterThan(try r.run(up).rowsAffected, 0)
        var del = QueryDef(); del.type = .delete; del.tables = ["Orders"]; del.fields = [QueryField(table: "Orders", field: "Total", criteria: "> 90")]
        XCTAssertGreaterThan(try r.run(del).rowsAffected, 0)
        var ap = QueryDef(); ap.type = .append; ap.targetTable = "BigOrders"; ap.tables = ["Orders"]
        ap.fields = [QueryField(table: "Orders", field: "OrderID"), QueryField(table: "Orders", field: "Total", criteria: "<5")]
        let before = try p.db.scalar("SELECT COUNT(*) FROM BigOrders").intValue!
        _ = try r.run(ap); XCTAssertGreaterThan(try p.db.scalar("SELECT COUNT(*) FROM BigOrders").intValue!, before)
    }

    func testCrosstab() throws {
        let p = try newProject(); try seedSales(p, customers: 6, orders: 60)
        var q = QueryDef(); q.type = .crosstab; q.tables = ["Customers", "Orders"]
        q.joins = [QueryJoin(leftTable: "Customers", leftField: "CustomerID", rightTable: "Orders", rightField: "CustomerID")]
        var a = QueryField(table: "Customers", field: "Name"); a.crosstab = "Row Heading"
        var b = QueryField(table: "Customers", field: "Country"); b.crosstab = "Column Heading"
        var c = QueryField(table: "Orders", field: "Total", aggregate: .sum); c.crosstab = "Value"
        q.fields = [a, b, c]
        let r = try QueryRunner(project: p).run(q); XCTAssertEqual(r.columns, ["Name", "UK", "US"]); XCTAssertEqual(r.rows.count, 6)
    }

    func testSQLEditorValidationAndHistory() throws {
        let p = try newProject(); try seedSales(p, customers: 3, orders: 3); let r = QueryRunner(project: p)
        XCTAssertNil(r.validate("SELECT * FROM Customers")); XCTAssertNotNil(r.validate("SELEC * FROM"))
        XCTAssertNotNil(r.validate("SELECT nope FROM Customers"))
        _ = try r.execute(sql: "SELECT 1"); XCTAssertEqual(try r.history().first, "SELECT 1")
        XCTAssertFalse(try r.explain("SELECT * FROM Orders WHERE CustomerID=1").isEmpty)
    }

    func testFormBindingPersists() throws {
        let p = try newProject(); try seedSales(p, customers: 3, orders: 3)
        let form = FormDef.generate(for: try p.loadTable("Customers"))
        try p.saveObject(.form, name: "CustomerForm", definition: form.json())
        let loaded = FormDef.from(json: try p.object(.form, "CustomerForm")!.definition)
        XCTAssertEqual(loaded.recordSource, "Customers"); XCTAssertTrue(loaded.controls.contains { $0.field == "Email" })
        let td = try TableData(project: p, table: loaded.recordSource)
        let id = try td.insert(Dictionary(uniqueKeysWithValues: loaded.controls.filter { $0.type == .textBox && !$0.field.isEmpty && $0.field != "CustomerID" }.map { ($0.field, $0.field == "Name" ? "FormUser" : ($0.field == "Email" ? "f@f.f" : "US")) }))
        XCTAssertEqual(try p.db.scalar("SELECT Name FROM Customers WHERE rowid=?", [.int(id)]).description, "FormUser")
    }

    func testReportGenerationAndPDF() throws {
        let p = try newProject(); try seedSales(p, customers: 10, orders: 400)
        var rep = ReportDef.generate(for: try p.loadTable("Orders")); rep.groupBy = "CustomerID"
        rep.columns[3].aggregate = "sum"; rep.conditional = [ConditionalFormat(field: "Total", op: ">", value: "400", color: "#FF0000")]
        let lines = try ReportEngine.layout(project: p, report: rep)
        XCTAssertEqual(lines.filter { $0.kind == .groupHeader }.count, 10); XCTAssertEqual(lines.filter { $0.kind == .grandTotal }.count, 1)
        XCTAssertTrue(lines.contains { $0.colors.contains { $0 == "#FF0000" } })
        let pdf = dir.appendingPathComponent("r.pdf"); let pages = try ReportEngine.renderPDF(project: p, report: rep, to: pdf)
        XCTAssertGreaterThan(pages, 5); XCTAssertTrue(try Data(contentsOf: pdf).starts(with: Data("%PDF".utf8)))
    }

    func testImportExportRoundTrips() throws {
        let p = try newProject(); try seedSales(p, customers: 20, orders: 100)
        let csv = dir.appendingPathComponent("c.csv"); try ImportExport.exportDelimited(project: p, table: "Customers", to: csv)
        let pv = try ImportExport.previewDelimited(url: csv, delimiter: ","); XCTAssertEqual(pv.headers, ["CustomerID", "Name", "Email", "Country"]); XCTAssertEqual(pv.types[0], .integer)
        XCTAssertEqual(try ImportExport.importDelimited(project: p, url: csv, delimiter: ",", table: "Customers2"), 20)
        let tsv = dir.appendingPathComponent("c.tsv"); try ImportExport.exportDelimited(project: p, table: "Customers", to: tsv, delimiter: "\t")
        XCTAssertEqual(try ImportExport.importDelimited(project: p, url: tsv, delimiter: "\t", table: "Customers3"), 20)
        let js = dir.appendingPathComponent("c.json"); try ImportExport.exportJSON(project: p, table: "Customers", to: js)
        XCTAssertEqual(try ImportExport.importJSON(project: p, url: js, table: "CustJ"), 20)
        let x = dir.appendingPathComponent("o.xlsx"); try ImportExport.exportXLSX(project: p, table: "Orders", to: x)
        XCTAssertEqual(try ImportExport.readXLSX(url: x).count, 101)
        XCTAssertEqual(try ImportExport.importXLSX(project: p, url: x, table: "OrdersX"), 100)
        let sq = dir.appendingPathComponent("out.sqlite"); try ImportExport.exportSQLite(project: p, to: sq)
        let p2 = try newProject("imp.sqlite"); let names = try ImportExport.importSQLite(project: p2, url: sq)
        XCTAssertTrue(names.contains("Orders")); XCTAssertGreaterThanOrEqual(try p2.relationships().count, 1)   // schema + relationships preserved
        XCTAssertEqual(try p2.db.scalar("SELECT COUNT(*) FROM Orders").intValue, 100)
    }

    func testCSVParsingEdgeCases() {
        let rows = CSV.parse("a,b\n\"x,1\",\"he said \"\"hi\"\"\"\n\"multi\nline\",z\r\n")
        XCTAssertEqual(rows, [["a", "b"], ["x,1", "he said \"hi\""], ["multi\nline", "z"]])
    }

    func testImportFailsAtomically() throws {
        let p = try newProject()
        try p.createTable(TableDef(name: "N", fields: [FieldDef(name: "A", type: .integer)]))
        let f = dir.appendingPathComponent("bad.csv"); try "A\n1\n2\nxyz\n".write(to: f, atomically: true, encoding: .utf8)
        XCTAssertThrowsError(try ImportExport.importDelimited(project: p, url: f, delimiter: ",", table: "N", createTable: false))
        XCTAssertEqual(try p.db.scalar("SELECT COUNT(*) FROM N").intValue, 0)   // rolled back
    }

    func testCrashDoesNotCorruptUncommittedTransaction() throws {
        let p = try newProject(); try seedSales(p, customers: 5, orders: 5)
        try p.db.execute("BEGIN"); try p.db.execute("INSERT INTO Customers(Name,Email) VALUES('lost','l@l.l')")
        // simulate crash: drop connection without commit
        p.db.close()
        let p2 = try Project(url: p.url)
        XCTAssertEqual(try p2.db.scalar("SELECT COUNT(*) FROM Customers WHERE Name='lost'").intValue, 0)
        XCTAssertEqual(try DatabaseTools(project: p2).integrityCheck(), ["ok"])
    }

    func testToolsStatsDuplicatesDocsDependencies() throws {
        let p = try newProject(); try seedSales(p, customers: 6, orders: 12); let t = DatabaseTools(project: p)
        try p.db.execute("PRAGMA foreign_keys=OFF"); try p.db.execute("INSERT INTO Customers(Name,Email) VALUES('Customer 1','dup@d.d')")
        XCTAssertEqual(try t.findDuplicates(table: "Customers", fields: ["Name"]).first?.count, 2)
        XCTAssertEqual(try t.statistics().first { $0.name == "Orders" }?.rows, 12)
        XCTAssertTrue(try t.documentation().contains("## Table: Orders"))
        try p.saveObject(.query, name: "q1", definition: "{\"tables\":[\"Orders\"]}")
        XCTAssertTrue(try t.dependencies(of: "Orders").contains("Query: q1"))
        try t.createIndex(table: "Orders", name: "ix_t", columns: ["Total"], unique: false); XCTAssertTrue(try t.indexes(table: "Orders").contains { $0.name == "ix_t" })
        try t.compactAndOptimize()
        XCTAssertEqual(try TableData(project: p, table: "Customers").findReplace(find: "customer", replace: "Client", field: "Name"), 7)
    }

    func testObjectsFoldersRenameDuplicate() throws {
        let p = try newProject()
        try p.saveObject(.query, name: "A", definition: "{}"); try p.duplicateObject(.query, "A"); try p.renameObject(.query, "A", "B")
        XCTAssertEqual(try p.objects(.query).map(\.name), ["B", "Copy of A"])
        try p.setFolder(.query, "B", folder: "Reports"); XCTAssertEqual(try p.object(.query, "B")?.folder, "Reports")
        try p.deleteObject(.query, "B"); XCTAssertEqual(try p.objects(.query).count, 1)
    }

    final class Host: MacroHost {
        var calls: [String] = []; var values: [String: String] = ["Qty": "3"]
        func openForm(_ n: String, filter: String) { calls.append("openForm:\(n):\(filter)") }
        func closeForm(_ n: String) { calls.append("closeForm:\(n)") }
        func openReport(_ n: String, filter: String) { calls.append("openReport:\(n)") }
        func openQuery(_ n: String) { calls.append("openQuery:\(n)") }
        func applyFilter(_ f: String) { calls.append("filter:\(f)") }
        func goToRecord(_ w: String) { calls.append("goto:\(w)") }
        func message(_ t: String, title: String) { calls.append("msg:\(t)") }
        func controlValue(_ n: String) -> String? { values[n] }
        func setControlValue(_ n: String, _ v: String) { values[n] = v; calls.append("set:\(n)=\(v)") }
        func runScript(_ n: String) throws { calls.append("script:\(n)") }
    }

    func testMacroEngine() throws {
        let p = try newProject(); try seedSales(p, customers: 3, orders: 3); let h = Host(); let m = MacroEngine(project: p, host: h)
        let def = MacroDef(steps: [
            MacroStep(.ifBlock, ["condition": "[Qty] > 2"], children: [MacroStep(.messageBox, ["message": "big [Qty]"])], else: [MacroStep(.messageBox, ["message": "small"])]),
            MacroStep(.loop, ["count": "3", "var": "n"], children: [MacroStep(.runSQL, ["sql": "INSERT INTO Customers(Name,Email) VALUES('L' || [n], 'l' || [n] || '@x')"])]),
            MacroStep(.onError, [:], children: [MacroStep(.runSQL, ["sql": "INSERT INTO Orders(CustomerID,Total) VALUES(999,1)"])], else: [MacroStep(.messageBox, ["message": "caught"])]),
            MacroStep(.setValue, ["item": "Qty", "expression": "9"]), MacroStep(.openForm, ["form": "F", "filter": "id=[Qty]"]), MacroStep(.stop), MacroStep(.messageBox, ["message": "never"])])
        try p.saveObject(.macro, name: "M", definition: def.json()); try m.run(named: "M")
        XCTAssertEqual(h.calls, ["msg:big 3", "msg:caught", "set:Qty=9", "openForm:F:id=9"])
        XCTAssertEqual(try p.db.scalar("SELECT COUNT(*) FROM Customers WHERE Name LIKE 'L%'").intValue, 3)
        // unhandled error propagates
        XCTAssertThrowsError(try m.run(MacroDef(steps: [MacroStep(.runSQL, ["sql": "SELECT * FROM nonexistent"])])))
    }

    func testScriptingSandboxAndConsent() throws {
        let p = try newProject(); try seedSales(p, customers: 3, orders: 3); let h = Host(); let s = ScriptEngine(project: p, host: h)
        s.consent = { _, _ in false }
        XCTAssertThrowsError(try s.run(name: "x", source: "// @permissions read\n1+1"))                 // no consent -> never runs
        s.consent = { _, _ in true }
        XCTAssertEqual(try s.run(name: "r", source: "// @permissions read\nconsole.log(db.query('SELECT COUNT(*) AS n FROM Customers')[0].n)"), "3")
        XCTAssertThrowsError(try s.run(name: "w", source: "// @permissions read\ndb.execute('DELETE FROM Customers')"))     // write denied
        XCTAssertThrowsError(try s.run(name: "n", source: "db.query('SELECT 1')"))                                           // no permissions declared
        _ = try s.run(name: "w2", source: "// @permissions read, write, ui\ndb.execute('INSERT INTO Customers(Name,Email) VALUES(?,?)',['S','s@s']); app.message('done')")
        XCTAssertEqual(try p.db.scalar("SELECT COUNT(*) FROM Customers").intValue, 4); XCTAssertTrue(h.calls.contains("msg:done"))
        XCTAssertThrowsError(try s.run(name: "fs", source: "// @permissions read, write, ui\nrequire('fs')"))                   // no node/file APIs
        XCTAssertThrowsError(try s.run(name: "a", source: "// @permissions read, write\ndb.execute(\"ATTACH 'x' AS y\")"))
    }

    func testMDBImportAvailabilityReported() throws {
        let f = dir.appendingPathComponent("fake.accdb"); try Data("not an access file".utf8).write(to: f)
        let p = try newProject()
        // Must fail cleanly (either mdbtools missing or file invalid) and never corrupt the project.
        XCTAssertThrowsError(try ImportExport.importAccessFile(project: p, url: f))
        XCTAssertEqual(try p.tableNames(), [])
    }

    func testPerformanceLargeDataset() throws {
        let p = try newProject(); try seedSales(p, customers: 1000, orders: 50_000)
        let td = try TableData(project: p, table: "Orders")
        XCTAssertEqual(try td.count(), 50_000)
        measure { _ = try? td.fetch(offset: 40_000, limit: 500) }
        td.sorts = [SortSpec(field: "Total")]; XCTAssertEqual(try td.fetch(limit: 100).rows.count, 100)
    }

    func testSampleDatabaseEndToEnd() throws {
        let p = try newProject("sample.sqlite"); try SampleDatabase.populate(p)
        XCTAssertEqual(try p.tableNames().count, 4)
        XCTAssertEqual(try p.relationships().count, 3)
        for k in [ObjectKind.query, .form, .report, .macro, .module] { XCTAssertFalse(try p.objects(k).isEmpty, "\(k)") }
        // saved query runs
        let q = try JSONDecoder().decode(QueryDef.self, from: Data(try p.object(.query, "Revenue by Country")!.definition.utf8))
        let r = try QueryRunner(project: p).run(q); XCTAssertEqual(r.rows.count, 7)
        // report from the sample renders
        let rep = ReportDef.from(json: try p.object(.report, "Products by Category")!.definition)
        XCTAssertGreaterThan(try ReportEngine.renderPDF(project: p, report: rep, to: dir.appendingPathComponent("p.pdf")), 0)
        // referential integrity holds on the sample (cannot delete a customer with orders)
        XCTAssertThrowsError(try p.db.execute("DELETE FROM Customers WHERE CustomerID=1"))
        XCTAssertEqual(try DatabaseTools(project: p).integrityCheck(), ["ok"])
        XCTAssertEqual(ObjectKind.query.singular, "Query")
    }

    // MARK: Microsoft Access (.accdb / .mdb) read + write via the Jackcess bridge
    func accessRoundTrip(ext: String) throws {
        try XCTSkipUnless(AccessBridge.isAvailable, AccessBridge.missingReason)
        let src = try newProject("src.sqlite"); try SampleDatabase.populate(src, customers: 25, orders: 120)
        try src.db.execute("UPDATE Customers SET Notes = 'Line1\nLine2\ttab' WHERE CustomerID = 3")   // newline/tab escaping
        let file = dir.appendingPathComponent("out.\(ext)")
        try AccessBridge.export(project: src, to: file)
        XCTAssertTrue(FileManager.default.fileExists(atPath: file.path))

        // Independent validation: a different implementation (mdbtools) must also recognise the file as Access.
        if ImportExport.mdbToolsAvailable {
            let t = String(data: try ImportExport.shellData(ImportExport.mdbBin("mdb-tables")!, ["-1", file.path]), encoding: .utf8)!
            XCTAssertEqual(Set(t.split(separator: "\n").map(String.init).filter { !$0.hasPrefix("USysMx") }), ["Customers", "Products", "Orders", "OrderDetails"])
            XCTAssertTrue(t.contains("USysMxObjects"))   // app data lives inside the Access file
            let csv = String(data: try ImportExport.shellData(ImportExport.mdbBin("mdb-export")!, [file.path, "Products"]), encoding: .utf8)!
            XCTAssertEqual(CSV.parse(csv).count, 25)   // header + 24 products
        }

        let dst = try newProject("back-\(ext).sqlite")
        let r = try AccessBridge.importFile(project: dst, url: file)
        XCTAssertEqual(Set(r.tables), Set(try src.tableNames()))
        for t in try src.tableNames() {
            XCTAssertEqual(try dst.db.scalar("SELECT COUNT(*) FROM \(t)").intValue, try src.db.scalar("SELECT COUNT(*) FROM \(t)").intValue, t)
        }
        // schema fidelity
        let oc = try dst.loadTable("Orders"), cu = try dst.loadTable("Customers")
        XCTAssertTrue(oc.fields.first { $0.name == "OrderID" }!.isPrimaryKey)
        XCTAssertEqual(oc.fields.first { $0.name == "OrderID" }!.type, .autoNumber)
        XCTAssertEqual(oc.fields.first { $0.name == "OrderDate" }!.type, .dateTime)
        XCTAssertEqual(oc.fields.first { $0.name == "Shipped" }!.type, .boolean)
        XCTAssertEqual(try dst.loadTable("Products").fields.first { $0.name == "UnitPrice" }!.type, .currency)
        XCTAssertEqual(cu.fields.first { $0.name == "Notes" }!.type, .longText)
        XCTAssertEqual(cu.fields.first { $0.name == "Email" }!.type, .hyperlink)
        // values
        XCTAssertEqual(try dst.db.scalar("SELECT Notes FROM Customers WHERE CustomerID=3").description, "Line1\nLine2\ttab")
        XCTAssertEqual(try dst.db.scalar("SELECT Company FROM Customers WHERE CustomerID=7").description, "Company 7 Ltd")
        XCTAssertEqual(try dst.db.scalar("SELECT OrderDate FROM Orders WHERE OrderID=1").description, try src.db.scalar("SELECT OrderDate FROM Orders WHERE OrderID=1").description.prefix(10) + " 00:00:00")
        XCTAssertEqual(try dst.db.scalar("SELECT ROUND(SUM(UnitPrice),2) FROM Products").doubleValue, try src.db.scalar("SELECT ROUND(SUM(UnitPrice),2) FROM Products").doubleValue)
        XCTAssertEqual(try dst.db.scalar("SELECT SUM(Active) FROM Customers").intValue, try src.db.scalar("SELECT SUM(Active) FROM Customers").intValue)
        XCTAssertEqual(try dst.db.scalar("SELECT COUNT(*) FROM Customers WHERE Contact IS NULL").intValue, 0)
        // relationships incl. integrity + cascade flags
        let rels = try dst.relationships()
        XCTAssertEqual(rels.count, 3)
        let od = rels.first { $0.childTable == "OrderDetails" && $0.parentTable == "Orders" }!
        XCTAssertTrue(od.enforceIntegrity); XCTAssertTrue(od.cascadeDelete); XCTAssertTrue(od.cascadeUpdate)
        XCTAssertThrowsError(try dst.db.execute("INSERT INTO Orders(CustomerID) VALUES(9999)"))      // enforced after import
        XCTAssertEqual(try DatabaseTools(project: dst).integrityCheck(), ["ok"])
        // new rows continue the AutoNumber sequence
        try dst.db.execute("INSERT INTO Orders(CustomerID) VALUES(1)")
        XCTAssertEqual(try dst.db.scalar("SELECT MAX(OrderID) FROM Orders").intValue, 121)
    }
    func testAccessAccdbRoundTrip() throws { try accessRoundTrip(ext: "accdb") }
    func testAccessMdbRoundTrip() throws { try accessRoundTrip(ext: "mdb") }

    func testAccessExportFailureLeavesNoFile() throws {
        try XCTSkipUnless(AccessBridge.isAvailable, AccessBridge.missingReason)
        let p = try newProject()
        try p.createTable(TableDef(name: "Bad", fields: [FieldDef(name: "has.dot!", type: .shortText)]))   // illegal Access column name
        let f = dir.appendingPathComponent("bad.accdb")
        XCTAssertThrowsError(try AccessBridge.export(project: p, to: f)) { XCTAssertFalse("\($0)".contains("TblSpec"), "bridge packaging error: \($0)"); XCTAssertFalse("\($0)".contains("couldn’t be")) }
        XCTAssertFalse(FileManager.default.fileExists(atPath: f.path))
        XCTAssertThrowsError(try AccessBridge.export(project: p, to: dir.appendingPathComponent("x.txt")))
    }

    // MARK: AccessDocument — the .accdb is the only file
    func docDir() throws -> URL { let d = dir.appendingPathComponent("docs-\(UUID().uuidString.prefix(4))"); try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true); return d }

    func testDocumentStoresEverythingInAccdbOnly() throws {
        try XCTSkipUnless(AccessBridge.isAvailable, AccessBridge.missingReason)
        let d = try docDir(); let file = d.appendingPathComponent("Sales.accdb")
        let doc = try SampleDatabase.createDocument(at: file, customers: 15, orders: 60)
        // a design change with metadata Access can't hold natively
        var t = try doc.project.loadTable("Customers"); t.fields[1].description = "Legal name"; t.fields[2].validationRule = "length(Contact) > 2"; t.fields[2].validationText = "Too short"; t.fields[2].format = ">"
        t.fields.append(FieldDef(name: "NameLen", type: .calculated, calculation: "length(Company)"))
        t.fields[3].lookupSource = "UK;USA;Canada"; t.fields[3].limitToList = false    // a Lookup property must survive the accdb round trip too
        try doc.project.alterTable("Customers", to: t)
        let formJSON = try doc.project.object(.form, "Customer Details")!.definition
        let macroJSON = try doc.project.object(.macro, "Open Customers")!.definition
        try doc.project.setFolder(.table, "Products", folder: "Catalog")
        try doc.project.createTable(TableDef(name: "Docs", fields: [FieldDef(name: "ID", type: .autoNumber, isPrimaryKey: true), FieldDef(name: "File", type: .attachment)]))
        try doc.project.db.execute("INSERT INTO Docs DEFAULT VALUES"); try TableData(project: doc.project, table: "Docs").updateBlob(rowid: 1, field: "File", data: AttachmentCodec.encode(name: "a.bin", data: Data([0, 1, 2, 255])))
        try doc.project.setDataMacro(table: "Customers", event: "AfterInsert", MacroDef(steps: [MacroStep(.comment, ["text": "audit"])]))
        try doc.project.db.execute("INSERT INTO Customers(Company,Contact,Email) VALUES('Zed Co','Zed Z','z@z.z')")
        XCTAssertTrue(doc.isDirty)
        var expectedNames: [ObjectKind: [String]] = [:]
        for k in [ObjectKind.query, .form, .report, .macro, .module] { expectedNames[k] = try doc.project.objects(k).map(\.name) }
        try doc.close()
        // at rest: ONLY the Access file exists, nowhere else
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: d.path), ["Sales.accdb"])
        XCTAssertFalse(FileManager.default.fileExists(atPath: AccessDocument.workingDir(for: file).path), "working copy must be removed on clean close")

        let re = try AccessDocument.open(url: file)
        XCTAssertFalse(re.isDirty)
        XCTAssertEqual(try re.project.db.scalar("SELECT COUNT(*) FROM Customers").intValue, 16)
        XCTAssertEqual(try re.project.db.scalar("SELECT COUNT(*) FROM Orders").intValue, 60)
        XCTAssertEqual(try re.project.relationships().count, 3)
        for k in [ObjectKind.query, .form, .report, .macro, .module] { XCTAssertEqual(try re.project.objects(k).map(\.name), expectedNames[k], "\(k)") }
        XCTAssertEqual(try re.project.object(.form, "Customer Details")!.definition, formJSON)       // forms live inside the accdb
        XCTAssertEqual(try re.project.object(.macro, "Open Customers")!.definition, macroJSON)
        XCTAssertEqual(try re.project.objects(.table).first { $0.name == "Products" }?.folder, "Catalog")
        guard case .blob(let att) = try re.project.db.scalar("SELECT File FROM Docs") else { return XCTFail("attachment lost in the accdb round trip") }
        XCTAssertEqual(AttachmentCodec.decode(att)?.name, "a.bin"); XCTAssertEqual(AttachmentCodec.decode(att)?.data, Data([0, 1, 2, 255]))
        XCTAssertEqual(re.project.dataMacro(table: "Customers", event: "AfterInsert")?.steps.first?.args["text"], "audit")     // data macros live in the accdb
        let cu = try re.project.loadTable("Customers")
        XCTAssertEqual(cu.fields.first { $0.name == "Company" }!.description, "Legal name")
        XCTAssertEqual(cu.fields.first { $0.name == "Contact" }!.validationRule, "length(Contact) > 2")
        XCTAssertEqual(cu.fields.first { $0.name == "Contact" }!.format, ">")
        XCTAssertEqual(cu.fields.first { $0.name == "NameLen" }?.type, .calculated)
        XCTAssertEqual(cu.fields[3].lookupSource, "UK;USA;Canada"); XCTAssertFalse(cu.fields[3].limitToList)
        XCTAssertEqual(try re.project.db.scalar("SELECT NameLen FROM Customers WHERE Company='Zed Co'").intValue, 6)
        XCTAssertThrowsError(try TableData(project: re.project, table: "Customers").insert(["Company": "X", "Contact": "ab"]))   // validation survived
        // the user-visible table list does not include app-internal tables
        XCTAssertFalse(try re.project.tableNames().contains { $0.hasPrefix("USysMx") })
        // edit → save → reopen shows the change
        try re.project.db.execute("UPDATE Customers SET Company='Renamed Co' WHERE Company='Zed Co'")
        try re.close()
        let again = try AccessDocument.open(url: file)
        XCTAssertEqual(try again.project.db.scalar("SELECT COUNT(*) FROM Customers WHERE Company='Renamed Co'").intValue, 1)
        try again.close()
    }

    func testDocumentCrashRecoveryAndNoDataLossOnFailedSave() throws {
        try XCTSkipUnless(AccessBridge.isAvailable, AccessBridge.missingReason)
        let d = try docDir(); let file = d.appendingPathComponent("Crash.accdb")
        let doc = try AccessDocument.create(at: file)
        try doc.project.createTable(TableDef(name: "T", fields: [FieldDef(name: "ID", type: .autoNumber, isPrimaryKey: true), FieldDef(name: "V", type: .shortText)]))
        try doc.project.db.execute("INSERT INTO T(V) VALUES('saved')")
        try doc.save()
        XCTAssertNil(AccessDocument.pendingRecovery(for: file))
        Thread.sleep(forTimeInterval: 1.2)
        try doc.project.db.execute("INSERT INTO T(V) VALUES('unsaved')")       // changed after last save...
        doc.project.db.close()                                                 // ...then "crash": no save, no cleanup
        XCTAssertNotNil(AccessDocument.pendingRecovery(for: file))
        // the file on disk still has the last saved state (never half-written)
        let plain = try AccessDocument.open(url: file, recover: false)
        XCTAssertEqual(try plain.project.db.scalar("SELECT COUNT(*) FROM T").intValue, 1)
        try plain.close(save: false)
        // simulate crash again, then recover
        let doc2 = try AccessDocument.open(url: file)
        Thread.sleep(forTimeInterval: 1.2)
        try doc2.project.db.execute("INSERT INTO T(V) VALUES('unsaved2')"); doc2.project.db.close()
        let rec = try AccessDocument.open(url: file, recover: true)
        XCTAssertEqual(try rec.project.db.scalar("SELECT COUNT(*) FROM T").intValue, 2)
        XCTAssertTrue(rec.isDirty)
        try rec.close()                                                        // recovery then save → in the file
        XCTAssertNil(AccessDocument.pendingRecovery(for: file))
        let fin = try AccessDocument.open(url: file); XCTAssertEqual(try fin.project.db.scalar("SELECT COUNT(*) FROM T").intValue, 2); try fin.close()
    }

    func testDocumentSaveAsAndCopyLeaveOriginalIntact() throws {
        try XCTSkipUnless(AccessBridge.isAvailable, AccessBridge.missingReason)
        let d = try docDir(); let a = d.appendingPathComponent("A.accdb"), b = d.appendingPathComponent("B.accdb"), c = d.appendingPathComponent("C.mdb")
        let doc = try SampleDatabase.createDocument(at: a, customers: 5, orders: 10)
        try doc.saveCopy(to: c)                                               // backup as another Access file (old .mdb format)
        XCTAssertEqual(doc.url, a)
        try doc.project.db.execute("DELETE FROM OrderDetails; DELETE FROM Orders")
        try doc.saveAs(b); XCTAssertEqual(doc.url, b)
        try doc.close()
        let ra = try AccessDocument.open(url: a), rb = try AccessDocument.open(url: b), rc = try AccessDocument.open(url: c)
        XCTAssertEqual(try ra.project.db.scalar("SELECT COUNT(*) FROM Orders").intValue, 10)     // original untouched by SaveAs
        XCTAssertEqual(try rb.project.db.scalar("SELECT COUNT(*) FROM Orders").intValue, 0)
        XCTAssertEqual(try rc.project.db.scalar("SELECT COUNT(*) FROM Orders").intValue, 10)     // backup is a valid .mdb with the same content
        XCTAssertEqual(rc.format, "V2000")
        for x in [ra, rb, rc] { try x.close(save: false) }
        XCTAssertThrowsError(try AccessDocument.open(url: d.appendingPathComponent("x.macdb")))   // no other storage format
        XCTAssertThrowsError(try AccessDocument.create(at: d.appendingPathComponent("x.sqlite")))
    }

    func testDatasheetTotals() throws {
        let p = try newProject(); try seedSales(p, customers: 4, orders: 20)
        let o = try TableData(project: p, table: "Orders")
        XCTAssertEqual(try o.aggregate("COUNT", field: "OrderID").intValue, 20)
        let all = try o.aggregate("SUM", field: "Total").doubleValue ?? 0
        o.filter = "CustomerID = 1"                       // totals follow the active filter
        let some = try o.aggregate("SUM", field: "Total").doubleValue ?? 0
        XCTAssertGreaterThan(all, some); XCTAssertEqual(try o.aggregate("COUNT", field: "OrderID").intValue, 5)
        XCTAssertEqual(try o.aggregate("MAX", field: "CustomerID").intValue, 1)
        XCTAssertThrowsError(try o.aggregate("DROP", field: "Total"))      // only whitelisted functions
        XCTAssertThrowsError(try o.aggregate("SUM", field: "Nope\"; DROP TABLE Orders; --"))
    }

    func testFormModelBackwardCompatibilityAndAutoLayout() throws {
        // forms saved by earlier versions (no header / record-selector / textAlign keys) must still load
        let old = ##"{"recordSource":"Customers","title":"Old","width":640,"height":420,"controls":[{"type":"Text Box","name":"txtName","x":20,"y":20,"w":150,"h":24,"caption":"","field":"Name","rowSource":"","options":"","subformName":"","linkChild":"","linkMaster":"","onClick":"","fontName":"Helvetica","fontSize":11,"bold":false,"foreColor":"#000000","backColor":"#FFFFFF","borderColor":"#A6A6A6","validationRule":"","validationText":"","tabIndex":0,"enabled":true,"visible":true}],"allowEdits":true,"allowAdditions":true,"allowDeletions":true,"defaultView":"Single Form","backColor":"#FFFFFF","filter":"","orderBy":"","events":{}}"##
        let f = FormDef.from(json: old)
        XCTAssertEqual(f.recordSource, "Customers"); XCTAssertEqual(f.controls.count, 1); XCTAssertFalse(f.showHeader); XCTAssertNil(f.controls[0].textAlign)
        // auto form: header band, label+box per field, two columns, no overlaps, all bound
        let p = try newProject(); try seedSales(p, customers: 3, orders: 3)
        let g = FormDef.generate(for: try p.loadTable("Customers"))
        XCTAssertTrue(g.showHeader); XCTAssertEqual(g.title, "Customers")
        XCTAssertEqual(g.controls.filter { $0.type == .label }.count, g.controls.filter { !$0.field.isEmpty }.count)
        let boxes = g.controls.filter { !$0.field.isEmpty }
        for (i, a) in boxes.enumerated() { for b in boxes[(i + 1)...] { XCTAssertFalse(a.x < b.x + b.w && b.x < a.x + a.w && a.y < b.y + b.h && b.y < a.y + a.h, "\(a.name) overlaps \(b.name)") } }
        XCTAssertGreaterThan(Set(boxes.map(\.x)).count, 1)            // two columns
        // round trip keeps new properties
        var h = g; h.controls[0].textAlign = "center"; XCTAssertEqual(FormDef.from(json: h.json()).controls[0].textAlign, "center")
        XCTAssertTrue(FormDef.from(json: h.json()).showHeader)
    }

    func testSavedReportsAndQueriesTolerateMissingKeys() throws {
        let r = try JSONDecoder().decode(ReportDef.self, from: Data(#"{"recordSource":"Orders","title":"T","columns":[{"field":"Total"}]}"#.utf8))
        XCTAssertEqual(r.columns.first?.field, "Total"); XCTAssertEqual(r.columns.first?.header, "Total"); XCTAssertTrue(r.showPageNumbers); XCTAssertEqual(r.pageWidth, 612)
        let q = try JSONDecoder().decode(QueryDef.self, from: Data(#"{"tables":["Orders"],"fields":[{"table":"Orders","field":"Total"}]}"#.utf8))
        XCTAssertEqual(q.tables, ["Orders"]); XCTAssertEqual(q.fields.first?.field, "Total"); XCTAssertEqual(q.type, .select)
        XCTAssertEqual(try q.generateSQL().sql, "SELECT \"Orders\".\"Total\" FROM \"Orders\"")
    }

    func testWizardStyleObjectsFromFieldSubsets() throws {
        let p = try newProject(); try seedSales(p, customers: 3, orders: 3)
        let def = try p.loadTable("Customers"); let picked = def.fields.filter { ["Name", "Country"].contains($0.name) }
        let f = FormDef.generate(for: TableDef(name: "Customers", fields: picked))
        XCTAssertEqual(Set(f.controls.filter { !$0.field.isEmpty }.map(\.field)), ["Name", "Country"])
        let r = ReportDef.generate(for: TableDef(name: "Customers", fields: picked)); XCTAssertEqual(r.columns.map(\.field), ["Name", "Country"])
        var q = QueryDef(); q.tables = ["Customers"]; q.fields = picked.map { QueryField(table: "Customers", field: $0.name) }
        XCTAssertEqual(try QueryRunner(project: p).run(q).columns, ["Name", "Country"])
    }

    func testControlStyleRoundTripAndOldFormsLoad() throws {
        var c = ControlDef(type: .label, name: "L", caption: "x"); c.italic = true; c.underline = true; c.fontName = "Georgia"
        let back = try JSONDecoder().decode(ControlDef.self, from: JSONEncoder().encode(c))
        XCTAssertTrue(back.italic); XCTAssertTrue(back.underline); XCTAssertEqual(back.fontName, "Georgia")
        let old = try JSONDecoder().decode(ControlDef.self, from: Data(#"{"type":"Label","name":"A"}"#.utf8))
        XCTAssertFalse(old.italic); XCTAssertFalse(old.underline)
    }

    func testNumberFormats() {
        XCTAssertEqual(NumberFormat.apply("1234.5", format: "Currency"), "$1,234.50")
        XCTAssertEqual(NumberFormat.apply("-1234.5", format: "Currency"), "-$1,234.50")
        XCTAssertEqual(NumberFormat.apply("0.256", format: "Percent"), "25.60%")
        XCTAssertEqual(NumberFormat.apply("1234.5", format: "Standard", decimals: 0), "1,235")
        XCTAssertEqual(NumberFormat.apply("3.14159", format: "Fixed", decimals: 3), "3.142")
        XCTAssertEqual(NumberFormat.apply("abc", format: "Currency"), "abc")
        XCTAssertEqual(NumberFormat.apply("12", format: ""), "12")
        let c = ControlDef(type: .textBox, name: "T")
        XCTAssertEqual(c.format, ""); XCTAssertNil(c.decimals)
    }

    // MARK: Access SQL dialect
    func accessDB() throws -> SQLiteDB {
        let db = try SQLiteDB(path: ":memory:")
        try db.execute("CREATE TABLE Emp(ID INTEGER PRIMARY KEY, Name TEXT, Salary REAL, Hired TEXT, Active INTEGER, Dept TEXT)")
        try db.execute("INSERT INTO Emp VALUES (1,'Ann Lee',50000,'2020-03-15',1,'Sales'),(2,'Bob Ray',42000.5,'2021-07-01',0,'Ops'),(3,'Cy Dunn',NULL,'2019-12-31',1,'Sales')")
        return db
    }
    func accessQuery(_ db: SQLiteDB, _ sql: String, _ p: [String: String] = [:]) throws -> QueryResult {
        let r = AccessSQL.translate(sql, knownColumns: ["id", "name", "salary", "hired", "active", "dept", "emp"])
        do { return try db.query(r.sql, r.parameters.map { .text(p[$0] ?? "") }) } catch { XCTFail("SQL: \(r.sql)  ERR: \(error)"); throw error }
    }
    func testAccessSQLTranslation() throws {
        let db = try accessDB()
        // brackets, True/False, IIf, Nz, & concatenation
        var r = try accessQuery(db, "SELECT [Name], IIf([Active]=True,'yes','no') AS [Flag], Nz([Salary],0) AS Pay FROM Emp ORDER BY [ID]")
        XCTAssertEqual(r.rows.map { $0[1].description }, ["yes", "no", "yes"]); XCTAssertEqual(r.rows[2][2].description, "0")
        r = try accessQuery(db, "SELECT [Name] & ' - ' & [Dept] AS Label FROM Emp WHERE ID = 1")
        XCTAssertEqual(r.rows[0][0].description, "Ann Lee - Sales")
        // Like wildcards, TOP n, DISTINCTROW
        r = try accessQuery(db, "SELECT Name FROM Emp WHERE Name Like \"*e*\" ORDER BY ID")
        XCTAssertEqual(r.rows.map { $0[0].description }, ["Ann Lee"])
        r = try accessQuery(db, "SELECT TOP 2 Name FROM Emp ORDER BY ID DESC")
        XCTAssertEqual(r.rows.count, 2); XCTAssertEqual(r.rows[0][0].description, "Cy Dunn")
        r = try accessQuery(db, "SELECT DISTINCTROW Dept FROM Emp ORDER BY Dept")
        XCTAssertEqual(r.rows.count, 2)
        // date literals and functions
        r = try accessQuery(db, "SELECT Name FROM Emp WHERE Hired >= #1/1/2020# AND Hired < #1/1/2022# ORDER BY ID")
        XCTAssertEqual(r.rows.count, 2)
        r = try accessQuery(db, "SELECT Year(Hired), Month(Hired), Day(Hired), DateAdd('m', 1, Hired), DateDiff('d', Hired, #2020-03-25#) FROM Emp WHERE ID = 1")
        XCTAssertEqual(r.rows[0].map(\.description), ["2020", "3", "15", "2020-04-15", "10"])
        // text functions
        r = try accessQuery(db, "SELECT Left(Name,3), Right(Name,3), Mid(Name,5,2), Len(Name), InStr(Name,'Lee'), UCase(Dept) FROM Emp WHERE ID = 1")
        XCTAssertEqual(r.rows[0].map(\.description), ["Ann", "Lee", "Le", "7", "5", "SALES"])
        // Format
        r = try accessQuery(db, "SELECT Format(Salary,'Currency'), Format(Salary,'#,##0.00'), Format(Hired,'yyyy-mm-dd'), Format(Hired,'mmm d, yyyy'), Format(0.256,'0.0%') FROM Emp WHERE ID = 1")
        XCTAssertEqual(r.rows[0].map(\.description), ["$50,000.00", "50,000.00", "2020-03-15", "Mar 15, 2020", "25.6%"])
        // Mod, integer division, qualified field with !
        r = try accessQuery(db, "SELECT 7 Mod 3, 7 \\ 2, Emp!Name FROM Emp WHERE ID = 1")
        XCTAssertEqual(r.rows[0][0].description, "1"); XCTAssertEqual(r.rows[0][2].description, "Ann Lee")
        // Switch, Choose, Val, IsNull
        r = try accessQuery(db, "SELECT Switch(ID=1,'one',ID=2,'two'), Choose(2,'a','b','c'), Val('12abc'), IsNull(Salary) FROM Emp WHERE ID = 3")
        XCTAssertEqual(r.rows[0].map(\.description), ["", "b", "12", "1"])
    }
    func testAccessParametersAndDomainFunctions() throws {
        let db = try accessDB()
        let t = AccessSQL.translate("SELECT * FROM Emp WHERE Dept = [Enter department] AND Salary > [Min Salary]", knownColumns: ["dept", "salary", "emp"])
        XCTAssertEqual(t.parameters, ["Enter department", "Min Salary"])
        XCTAssertEqual(t.sql.filter { $0 == "?" }.count, 2)
        // a bracketed column is not a parameter
        XCTAssertTrue(AccessSQL.translate("SELECT [Salary] FROM Emp", knownColumns: ["salary"]).parameters.isEmpty)
        // domain aggregates
        var r = try accessQuery(db, "SELECT DCount('*','Emp','Dept = \"Sales\"'), DSum('Salary','Emp'), DMax('Salary','Emp'), DLookup('Name','Emp','ID=2') FROM Emp WHERE ID = 1")
        XCTAssertEqual(r.rows[0][0].description, "2"); XCTAssertEqual(r.rows[0][1].description, "92000.5"); XCTAssertEqual(r.rows[0][3].description, "Bob Ray")
        r = try accessQuery(db, "SELECT Date() = date('now','localtime'), Len(Format(Now(),'yyyy-mm-dd hh:nn:ss')) FROM Emp WHERE ID = 1")
        XCTAssertEqual(r.rows[0][0].description, "1"); XCTAssertEqual(r.rows[0][1].description, "19")
    }

    func testAccessValidationRulesAndDefaults() throws {
        XCTAssertEqual(AccessSQL.fieldRule(field: "Age", rule: ">=0 And <=120").replacingOccurrences(of: " ", with: ""), "\"Age\">=0AND\"Age\"<=120")
        XCTAssertEqual(AccessSQL.fieldRule(field: "Code", rule: "Like \"A*\" Or Like \"B*\"").replacingOccurrences(of: " ", with: ""), "\"Code\"Like'A%'OR\"Code\"Like'B%'")
        XCTAssertEqual(AccessSQL.fieldRule(field: "N", rule: "Between 1 And 10"), "\"N\" Between 1 And 10")
        XCTAssertEqual(AccessSQL.fieldRule(field: "N", rule: "[N] > 5"), "\"N\" > 5")
        // a table whose rules use Access syntax and functions actually enforces them
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("accrule-\(UUID().uuidString).sqlite")
        let p = try Project(url: dir)
        try p.createTable(TableDef(name: "T", fields: [
            FieldDef(name: "ID", type: .autoNumber, isPrimaryKey: true),
            FieldDef(name: "Age", type: .integer, validationRule: ">=0 And <=120", validationText: "bad age"),
            FieldDef(name: "Code", type: .shortText, validationRule: "Like \"A*\""),
            FieldDef(name: "Created", type: .dateTime, defaultValue: "=Date()"),
            FieldDef(name: "Pct", type: .double, validationRule: "IIf(Pct > 1, False, True)")]))
        XCTAssertNoThrow(try p.db.execute("INSERT INTO T(Age, Code, Pct) VALUES (30, 'Abc', 0.5)"))
        XCTAssertThrowsError(try p.db.execute("INSERT INTO T(Age, Code) VALUES (130, 'Abc')"))
        XCTAssertThrowsError(try p.db.execute("INSERT INTO T(Age, Code) VALUES (30, 'Xyz')"))
        XCTAssertThrowsError(try p.db.execute("INSERT INTO T(Age, Code, Pct) VALUES (30, 'Abc', 2)"))
        let created = try p.db.scalar("SELECT Created FROM T").description
        XCTAssertEqual(created.count, 10)
    }

    func testSavedAccessQueryRunsThroughQueryRunner() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("accq-\(UUID().uuidString).sqlite")
        let p = try Project(url: dir)
        try p.createTable(TableDef(name: "Sales", fields: [FieldDef(name: "ID", type: .autoNumber, isPrimaryKey: true), FieldDef(name: "Region", type: .shortText),
                                                           FieldDef(name: "Amount Due", type: .currency), FieldDef(name: "Sold", type: .dateTime)]))
        try p.db.execute("INSERT INTO Sales(Region,\"Amount Due\",Sold) VALUES ('East',100,'2025-01-10'),('East',250,'2025-02-11'),('West',75,'2025-02-12'),('West',500,'2024-12-31')")
        var q = QueryDef(); q.rawSQL = "SELECT [Region], Sum([Amount Due]) AS [Total], Count(*) AS N FROM Sales WHERE [Sold] >= #1/1/2025# AND [Amount Due] > [Minimum] GROUP BY [Region] ORDER BY Sum([Amount Due]) DESC"
        // a bracketed column name is not a parameter, but [Minimum] is
        XCTAssertEqual(AccessSQL.translate(q.rawSQL!, knownColumns: p.knownColumnNames()).parameters, ["Minimum"])
        let r = try QueryRunner(project: p).run(q, parameters: ["Minimum": "80"])
        XCTAssertEqual(r.rows.map { $0.map(\.description) }, [["East", "350", "2"]])
        XCTAssertEqual(QueryRunner(project: p).validate("SELECT IIf([Amount Due] > 90, 'big', 'small') FROM Sales"), nil)
    }

    func testAccessDDL() throws {
        let p = try Project(url: FileManager.default.temporaryDirectory.appendingPathComponent("accddl-\(UUID().uuidString).sqlite"))
        let r = QueryRunner(project: p)
        func exec(_ sql: String) throws -> String { try r.execute(sql: sql).rows.first?.first?.description ?? "" }
        _ = try exec("CREATE TABLE Clients (ClientID COUNTER PRIMARY KEY, [Full Name] TEXT(80) NOT NULL, Notes MEMO, Balance CURRENCY, Joined DATETIME, Active YESNO)")
        var t = try p.loadTable("Clients")
        XCTAssertEqual(t.fields.map(\.type), [.autoNumber, .shortText, .longText, .currency, .dateTime, .boolean])
        XCTAssertEqual(t.fields[1].name, "Full Name"); XCTAssertEqual(t.fields[1].maxLength, 80); XCTAssertTrue(t.fields[1].required); XCTAssertTrue(t.fields[0].isPrimaryKey)
        _ = try exec("CREATE TABLE Invoices (InvID LONG, ClientID LONG, Amount DOUBLE, CONSTRAINT pk PRIMARY KEY (InvID), CONSTRAINT fk FOREIGN KEY (ClientID) REFERENCES Clients (ClientID))")
        XCTAssertEqual(try p.relationships().count, 1)
        XCTAssertEqual(try p.loadTable("Invoices").primaryKeys.map(\.name), ["InvID"])
        _ = try exec("ALTER TABLE Clients ADD COLUMN Region TEXT(20), Rating SINGLE")
        t = try p.loadTable("Clients"); XCTAssertEqual(t.fields.suffix(2).map(\.name), ["Region", "Rating"])
        _ = try exec("ALTER TABLE Clients ALTER COLUMN Rating DOUBLE"); XCTAssertEqual(try p.loadTable("Clients").fields.last?.type, .double)
        _ = try exec("ALTER TABLE Clients DROP COLUMN Region"); XCTAssertFalse(try p.loadTable("Clients").fields.contains { $0.name == "Region" })
        _ = try exec("CREATE UNIQUE INDEX ixName ON Clients ([Full Name])")
        XCTAssertThrowsError(try exec("CREATE TABLE Clients (A TEXT)"))
        XCTAssertThrowsError(try exec("CREATE TABLE Bad (A NOSUCHTYPE)"))
        try p.db.execute("INSERT INTO Clients([Full Name]) VALUES ('A')")
        XCTAssertThrowsError(try p.db.execute("INSERT INTO Clients([Full Name]) VALUES ('A')"))     // the unique index is enforced
        _ = try exec("DROP TABLE Invoices"); XCTAssertFalse(try p.tableNames().contains("Invoices"))
    }
    func testAccessCrosstabSQL() throws {
        let p = try Project(url: FileManager.default.temporaryDirectory.appendingPathComponent("acctx-\(UUID().uuidString).sqlite"))
        try p.createTable(TableDef(name: "Sales", fields: [FieldDef(name: "ID", type: .autoNumber, isPrimaryKey: true), FieldDef(name: "Region", type: .shortText), FieldDef(name: "Quarter", type: .shortText), FieldDef(name: "Amount", type: .currency)]))
        try p.db.execute("INSERT INTO Sales(Region,Quarter,Amount) VALUES ('East','Q1',100),('East','Q2',50),('East','Q1',25),('West','Q2',70),('West','Q3',10)")
        let r = QueryRunner(project: p)
        var res = try r.execute(sql: "TRANSFORM Sum([Amount]) AS Total SELECT [Region] FROM Sales GROUP BY [Region] ORDER BY [Region] PIVOT [Quarter]")
        XCTAssertEqual(res.columns, ["Region", "Q1", "Q2", "Q3"])
        XCTAssertEqual(res.rows.map { $0.map(\.description) }, [["East", "125", "50", ""], ["West", "", "70", "10"]])
        res = try r.execute(sql: "TRANSFORM Count(*) SELECT Region FROM Sales GROUP BY Region PIVOT Quarter IN ('Q1','Q2')")
        XCTAssertEqual(res.columns, ["Region", "Q1", "Q2"]); XCTAssertEqual(res.rows[0].map(\.description), ["East", "2", "1"])
        // through a saved QueryDef with a parameter
        var q = QueryDef(); q.rawSQL = "TRANSFORM Sum(Amount) SELECT Region FROM Sales WHERE Amount >= [Min] GROUP BY Region PIVOT Quarter"
        let rr = try r.run(q, parameters: ["Min": "50"]); XCTAssertEqual(rr.columns, ["Region", "Q1", "Q2"])
        XCTAssertNil(r.validate("TRANSFORM Sum(Amount) SELECT Region FROM Sales GROUP BY Region PIVOT Quarter"))
    }

    func testNullSafeConcatAggregatesAndPartition() throws {
        let db = try accessDB()
        var r = try accessQuery(db, "SELECT [Name] & ' (' & [Salary] & ')' & [Dept] FROM Emp WHERE ID = 3")      // Salary is Null: treated as empty
        XCTAssertEqual(r.rows[0][0].description, "Cy Dunn ()Sales")
        r = try accessQuery(db, "SELECT 'x' & Nz([Salary], 0) & Left([Name], 2), Emp.Name & '!' FROM Emp WHERE ID = 1")
        XCTAssertEqual(r.rows[0].map(\.description), ["x50000An", "Ann Lee!"])
        r = try accessQuery(db, "SELECT First(Name), Last(Name), Round(StDev(Salary),2), Round(VarP(Salary),2), Round(StDevP(Salary),2) FROM Emp")
        XCTAssertEqual(r.rows[0][0].description, "Ann Lee"); XCTAssertEqual(r.rows[0][1].description, "Cy Dunn")
        XCTAssertEqual(r.rows[0][2].description, "5656.5"); XCTAssertEqual(r.rows[0][3].description, "15998000.06"); XCTAssertEqual(r.rows[0][4].description, "3999.75")
        r = try accessQuery(db, "SELECT Partition(37, 0, 100, 10), Partition(-5, 0, 100, 10), Partition(150, 0, 100, 10) FROM Emp WHERE ID = 1")
        XCTAssertEqual(r.rows[0].map(\.description), [" 30: 39", "   : -1", "101:   "])
    }

    func testFormReferencesInQueries() throws {
        let t = AccessSQL.translate("SELECT * FROM Emp WHERE Dept = [Forms]![Employee Form]![Dept] AND ID > Forms!Main!MinID.Value AND Name <> [Forms].[x]", knownColumns: ["dept", "id", "name"])
        XCTAssertEqual(t.parameters.first, "Forms!Employee Form!Dept"); XCTAssertEqual(t.parameters[1], "Forms!Main!MinID")
        let db = try accessDB()
        let p = try Project(url: FileManager.default.temporaryDirectory.appendingPathComponent("accfr-\(UUID().uuidString).sqlite"))
        try p.createTable(TableDef(name: "Emp", fields: [FieldDef(name: "ID", type: .autoNumber, isPrimaryKey: true), FieldDef(name: "Dept", type: .shortText)]))
        try p.db.execute("INSERT INTO Emp(Dept) VALUES ('Sales'),('Ops'),('Sales')"); _ = db
        AccessSQL.formValueResolver = { ref in ref == "Forms!Main!Dept" ? "Sales" : nil }
        defer { AccessSQL.formValueResolver = nil }
        var q = QueryDef(); q.rawSQL = "SELECT ID FROM Emp WHERE Dept = [Forms]![Main]![Dept] ORDER BY ID"
        XCTAssertEqual(try QueryRunner(project: p).run(q).rows.map { $0[0].description }, ["1", "3"])
        q.rawSQL = "SELECT ID FROM Emp WHERE Dept = [Forms]![Closed]![Dept]"
        XCTAssertThrowsError(try QueryRunner(project: p).run(q))      // that form is not open
    }

    func testLookupFields() throws {
        let p = try Project(url: FileManager.default.temporaryDirectory.appendingPathComponent("acclk-\(UUID().uuidString).sqlite"))
        try p.createTable(TableDef(name: "Cat", fields: [FieldDef(name: "CatID", type: .autoNumber, isPrimaryKey: true), FieldDef(name: "CatName", type: .shortText)]))
        try p.db.execute("INSERT INTO Cat(CatName) VALUES ('Fruit'),('Veg')")
        try p.createTable(TableDef(name: "Item", fields: [FieldDef(name: "ID", type: .autoNumber, isPrimaryKey: true), FieldDef(name: "Size", type: .shortText),
                                                          FieldDef(name: "CatID", type: .integer)]))
        var d = try p.loadTable("Item")
        d.fields[1].lookupSource = "\"Small\";\"Medium\";\"Large\""; d.fields[2].lookupSource = "Cat"
        try p.alterTable("Item", to: d)
        let back = try p.loadTable("Item")
        XCTAssertEqual(back.fields[1].lookupSource, "\"Small\";\"Medium\";\"Large\""); XCTAssertTrue(back.fields[1].limitToList)   // round-trips through the field metadata
        XCTAssertEqual(p.lookupOptions(back.fields[1]).map(\.value), ["Small", "Medium", "Large"])
        XCTAssertEqual(p.lookupOptions(back.fields[2]), [LookupOption(value: "1", display: "Fruit"), LookupOption(value: "2", display: "Veg")])
        XCTAssertEqual(p.lookupOptions(FieldDef(name: "x", type: .shortText, calculation: "")).count, 0)
        var f = FieldDef(name: "q", type: .integer); f.lookupSource = "SELECT CatID, CatName FROM Cat ORDER BY CatName DESC"
        XCTAssertEqual(p.lookupOptions(f).map(\.display), ["Veg", "Fruit"])
        // typing a display text stores the bound value; values outside the list are rejected when Limit To List is on
        let td = try TableData(project: p, table: "Item")
        _ = try td.insert(["Size": "Medium", "CatID": "Veg"])
        XCTAssertEqual(try p.db.scalar("SELECT CatID FROM Item").description, "2")
        XCTAssertThrowsError(try td.insert(["Size": "Huge"]))
        d = try p.loadTable("Item"); d.fields[1].limitToList = false; try p.alterTable("Item", to: d)
        let td2 = try TableData(project: p, table: "Item")
        XCTAssertNoThrow(try td2.insert(["Size": "Huge"]))
    }

    final class RecordingHost: MacroHost {
        var calls: [String] = []; var values: [String: String] = [:]
        func openForm(_ name: String, filter: String) {}; func closeForm(_ name: String) {}; func openReport(_ name: String, filter: String) {}; func openQuery(_ name: String) {}
        func applyFilter(_ filter: String) {}; func goToRecord(_ which: String) {}; func message(_ text: String, title: String) { calls.append("msg:" + text) }
        func controlValue(_ name: String) -> String? { values[name] }; func setControlValue(_ name: String, _ value: String) { values[name] = value; calls.append("set:\(name)=\(value)") }
        func runScript(_ name: String) throws {}
        func openTable(_ name: String) { calls.append("table:" + name) }; func requery() { calls.append("requery") }; func beep() { calls.append("beep") }
        func runMenuCommand(_ name: String) { calls.append("cmd:" + name) }; func closeWindow(type: String, name: String) { calls.append("close:\(type):\(name)") }
    }
    func testMacroDoCmdActionsAndAccessExpressions() throws {
        let p = try Project(url: FileManager.default.temporaryDirectory.appendingPathComponent("accmac-\(UUID().uuidString).sqlite"))
        let host = RecordingHost(); host.values = ["Qty": "3", "Price": "4.5", "Name": "Zed", "Note": ""]
        let eng = MacroEngine(project: p, host: host)
        try eng.run(MacroDef(steps: [
            MacroStep(.setValue, ["item": "[Forms]![Order]![Total]", "expression": "=[Qty]*[Price]"]),
            MacroStep(.setValue, ["item": "Greeting", "expression": "=\"Hi \" & [Name] & Nz([Note], '!')"]),
            MacroStep(.ifBlock, ["condition": "IIf([Qty] > 2, 1, 0) = 1 And [Name] Like 'Z*'"], children: [MacroStep(.openTable, ["table": "Customers"]), MacroStep(.beep)], else: [MacroStep(.messageBox, ["message": "x"])]),
            MacroStep(.runMenuCommand, ["command": "Save"]), MacroStep(.closeWindow, ["type": "Form", "name": "Order"]), MacroStep(.requery)]))
        XCTAssertEqual(host.calls, ["set:[Forms]![Order]![Total]=13.5", "set:Greeting=Hi Zed", "table:Customers", "beep", "cmd:Save", "close:Form:Order", "requery"])
        // CancelEvent stops the macro and flags the event
        host.calls = []
        try eng.run(MacroDef(steps: [MacroStep(.beep), MacroStep(.cancelEvent), MacroStep(.beep)]))
        XCTAssertTrue(eng.cancelled); XCTAssertEqual(host.calls, ["beep"])
        // old saved macros (without the new actions) still decode
        XCTAssertEqual(MacroDef.from(json: #"{"steps":[{"action":"Comment","args":{"text":"x"}}]}"#).steps.count, 1)
    }

    func testControlRulesAndNewMacroActions() throws {
        var c = ControlDef(type: .textBox, name: "T"); c.rules = [ControlRule(expression: "[Qty] > 5", foreColor: "#FF0000", backColor: "#FFFF00", bold: true)]
        let back = try JSONDecoder().decode(ControlDef.self, from: JSONEncoder().encode(c))
        XCTAssertEqual(back.rules.count, 1); XCTAssertEqual(back.rules[0].expression, "[Qty] > 5"); XCTAssertTrue(back.rules[0].bold)
        XCTAssertTrue(try JSONDecoder().decode(ControlDef.self, from: Data(#"{"type":"Text Box","name":"A"}"#.utf8)).rules.isEmpty)
        final class H: MacroHost {
            var calls: [String] = []
            func openForm(_ n: String, filter: String) {}; func closeForm(_ n: String) {}; func openReport(_ n: String, filter: String) {}; func openQuery(_ n: String) {}
            func applyFilter(_ f: String) {}; func goToRecord(_ w: String) {}; func message(_ t: String, title: String) {}; func controlValue(_ n: String) -> String? { n == "Qty" ? "7" : nil }
            func setControlValue(_ n: String, _ v: String) {}; func runScript(_ n: String) throws {}
            func setProperty(item: String, property: String, value: String) { calls.append("prop:\(item).\(property)=\(value)") }
            func goToControl(_ name: String) { calls.append("goto:" + name) }
        }
        let h = H(); let p = try Project(url: FileManager.default.temporaryDirectory.appendingPathComponent("accsp-\(UUID().uuidString).sqlite"))
        try MacroEngine(project: p, host: h).run(MacroDef(steps: [MacroStep(.setProperty, ["item": "Notes", "property": "Visible", "value": "=IIf([Qty]>5,'Yes','No')"]), MacroStep(.goToControl, ["control": "Notes"])]))
        XCTAssertEqual(h.calls, ["prop:Notes.Visible=Yes", "goto:Notes"])
    }

    func testDataMacros() throws {
        let p = try Project(url: FileManager.default.temporaryDirectory.appendingPathComponent("accdm-\(UUID().uuidString).sqlite"))
        try p.createTable(TableDef(name: "Line", fields: [FieldDef(name: "ID", type: .autoNumber, isPrimaryKey: true), FieldDef(name: "Qty", type: .integer), FieldDef(name: "Price", type: .double),
                                                          FieldDef(name: "Total", type: .double), FieldDef(name: "Status", type: .shortText)]))
        try p.createTable(TableDef(name: "Audit", fields: [FieldDef(name: "ID", type: .autoNumber, isPrimaryKey: true), FieldDef(name: "What", type: .shortText)]))
        try p.setDataMacro(table: "Line", event: "BeforeChange", MacroDef(steps: [MacroStep(.setField, ["field": "Total", "value": "=Nz([Qty],0)*Nz([Price],0)"])]))
        try p.setDataMacro(table: "Line", event: "AfterInsert", MacroDef(steps: [MacroStep(.runSQL, ["sql": "INSERT INTO Audit(What) VALUES('inserted ' || [ID])"])]))
        try p.setDataMacro(table: "Line", event: "BeforeDelete", MacroDef(steps: [MacroStep(.ifBlock, ["condition": "[Status] = 'Locked'"], children: [MacroStep(.raiseError, ["message": "Locked lines can't be deleted."])])]))
        let td = try TableData(project: p, table: "Line")
        let id = try td.insert(["Qty": "3", "Price": "2.5", "Status": "Open"])
        XCTAssertEqual(try p.db.scalar("SELECT Total FROM Line WHERE rowid=\(id)").doubleValue, 7.5)          // BeforeChange computed it
        XCTAssertEqual(try p.db.scalar("SELECT What FROM Audit").description, "inserted 1")                      // AfterInsert ran
        try td.update(rowid: id, field: "Qty", text: "4")
        XCTAssertEqual(try p.db.scalar("SELECT Total FROM Line WHERE rowid=\(id)").doubleValue, 10)           // recomputed on update
        let id2 = try td.insert(["Qty": "1", "Price": "1", "Status": "Locked"])
        XCTAssertThrowsError(try td.delete(rowids: [id2])) { XCTAssertTrue("\($0)".contains("Locked lines")) }
        XCTAssertEqual(try p.db.scalar("SELECT COUNT(*) FROM Line").intValue, 2)                                 // the delete was rolled back
        try td.delete(rowids: [id]); XCTAssertEqual(try p.db.scalar("SELECT COUNT(*) FROM Line").intValue, 1)
        // RaiseError in an AfterInsert macro rolls the insert back
        try p.setDataMacro(table: "Line", event: "AfterInsert", MacroDef(steps: [MacroStep(.raiseError, ["message": "no inserts"])]))
        let td2 = try TableData(project: p, table: "Line")
        XCTAssertThrowsError(try td2.insert(["Qty": "9"])); XCTAssertEqual(try p.db.scalar("SELECT COUNT(*) FROM Line").intValue, 1)
        try p.setDataMacro(table: "Line", event: "AfterInsert", nil); XCTAssertNil(p.dataMacro(table: "Line", event: "AfterInsert"))
    }

    func testXMLAndHTMLExportImport() throws {
        let p = try Project(url: FileManager.default.temporaryDirectory.appendingPathComponent("accxml-\(UUID().uuidString).sqlite"))
        try p.createTable(TableDef(name: "Pets", fields: [FieldDef(name: "ID", type: .autoNumber, isPrimaryKey: true), FieldDef(name: "Pet Name", type: .shortText), FieldDef(name: "Note", type: .longText)]))
        try p.db.execute("INSERT INTO Pets([Pet Name], Note) VALUES ('Rex','a < b & \"c\"'),('Tom', NULL)")
        let xml = FileManager.default.temporaryDirectory.appendingPathComponent("pets-\(UUID().uuidString).xml"), html = xml.deletingPathExtension().appendingPathExtension("html")
        try ImportExport.exportXML(project: p, table: "Pets", to: xml); try ImportExport.exportHTML(project: p, table: "Pets", to: html)
        let x = try String(contentsOf: xml, encoding: .utf8)
        XCTAssertTrue(x.contains("<Pet_x0020_Name>Rex</Pet_x0020_Name>")); XCTAssertTrue(x.contains("a &lt; b &amp; &quot;c&quot;")); XCTAssertFalse(x.contains("<Note></Note>"))
        XCTAssertTrue(try String(contentsOf: html, encoding: .utf8).contains("<th>Pet Name</th>"))
        XCTAssertEqual(try ImportExport.importXML(project: p, url: xml, table: "Pets2"), 2)
        let back = try p.db.query("SELECT * FROM Pets2")
        XCTAssertEqual(back.columns.count, 3); XCTAssertEqual(back.rows.map { $0[1].description }, ["Rex", "Tom"]); XCTAssertEqual(back.rows[0][2].description, "a < b & \"c\"")
        XCTAssertEqual(ImportExport.xmlUnname(ImportExport.xmlName("Order #1 / né")), "Order #1 / né")
    }

    func testLinkedTables() throws {
        let p = try Project(url: FileManager.default.temporaryDirectory.appendingPathComponent("acclink-\(UUID().uuidString).sqlite"))
        let csv = FileManager.default.temporaryDirectory.appendingPathComponent("link-\(UUID().uuidString).csv")
        try "Name,Qty\nAnn,3\nBob,5\n".write(to: csv, atomically: true, encoding: .utf8)
        XCTAssertEqual(try LinkedTables.link(project: p, url: csv, kind: "csv", table: "Items"), 2)
        XCTAssertEqual(LinkedTables.info(p, "Items")?.kind, "csv"); XCTAssertEqual(LinkedTables.all(p).count, 1)
        let td = try TableData(project: p, table: "Items"); XCTAssertNotNil(td.linked)
        XCTAssertThrowsError(try td.insert(["Name": "X"])) { XCTAssertTrue("\($0)".contains("linked table")) }
        XCTAssertThrowsError(try td.delete(rowids: [1]))
        // the source changes → refresh replaces the rows in place
        try "Name,Qty\nAnn,3\nBob,5\nCy,9\n".write(to: csv, atomically: true, encoding: .utf8)
        XCTAssertEqual(try LinkedTables.refresh(project: p, table: "Items"), 3); XCTAssertEqual(try p.db.scalar("SELECT COUNT(*) FROM Items").intValue, 3)
        // new column in the source → the table is rebuilt
        try "Name,Qty,Note\nAnn,3,x\n".write(to: csv, atomically: true, encoding: .utf8)
        XCTAssertEqual(try LinkedTables.refresh(project: p, table: "Items"), 1); XCTAssertEqual(try p.loadTable("Items").fields.map(\.name), ["Name", "Qty", "Note"])
        // SQLite source
        let sq = FileManager.default.temporaryDirectory.appendingPathComponent("src-\(UUID().uuidString).sqlite")
        let sdb = try SQLiteDB(path: sq.path); try sdb.execute("CREATE TABLE Pets(ID INTEGER, Name TEXT); INSERT INTO Pets VALUES (1,'Rex'),(2,'Tom')")
        XCTAssertEqual(try LinkedTables.sqliteTables(sq), ["Pets"])
        XCTAssertEqual(try LinkedTables.link(project: p, url: sq, kind: "sqlite", source: "Pets", table: "LinkedPets"), 2)
        XCTAssertThrowsError(try LinkedTables.link(project: p, url: sq, kind: "sqlite", source: "Pets", table: "LinkedPets"))   // name taken
        try LinkedTables.unlink(p, "LinkedPets"); XCTAssertNil(LinkedTables.info(p, "LinkedPets"))
        XCTAssertNoThrow(try TableData(project: p, table: "LinkedPets").insert(["Name": "Zed"]))           // an unlinked table is editable again
        XCTAssertTrue(LinkedTables.sourceChanged(LinkInfo(path: csv.path, kind: "csv", refreshed: 0)))
    }

    func testReportGroupIntervalsHideDetailsAndSortDirection() throws {
        let p = try Project(url: FileManager.default.temporaryDirectory.appendingPathComponent("accrep-\(UUID().uuidString).sqlite"))
        try p.createTable(TableDef(name: "S", fields: [FieldDef(name: "ID", type: .autoNumber, isPrimaryKey: true), FieldDef(name: "Cust", type: .shortText), FieldDef(name: "Day", type: .dateTime), FieldDef(name: "Amt", type: .double)]))
        try p.db.execute("INSERT INTO S(Cust,Day,Amt) VALUES ('apple','2025-01-05',10),('Avocado','2025-02-07',5),('Banana','2025-04-01',7),('beet','2025-04-20',3)")
        var r = ReportDef(); r.recordSource = "S"; r.groupBy = "Cust"; r.groupInterval = "firstLetter"; r.sortBy = "Amt"
        r.columns = [ReportColumn(field: "Cust", header: "Cust"), { var c = ReportColumn(field: "Amt", header: "Amt"); c.aggregate = "sum"; return c }()]
        var lines = try ReportEngine.layout(project: p, report: r)
        XCTAssertEqual(lines.filter { $0.kind == .groupHeader }.map { $0.cells[0] }, ["Cust: A", "Cust: B"])
        XCTAssertEqual(lines.filter { $0.kind == .groupFooter }.map { $0.cells[1] }, ["15.00", "10.00"])
        r.sortDescending = true; lines = try ReportEngine.layout(project: p, report: r)
        XCTAssertEqual(lines.filter { $0.kind == .detail }.map { $0.cells[1] }, ["10.00", "5.00", "7.00", "3.00"])
        r.hideDetails = true; lines = try ReportEngine.layout(project: p, report: r)
        XCTAssertTrue(lines.filter { $0.kind == .detail }.isEmpty); XCTAssertEqual(lines.filter { $0.kind == .groupFooter }.count, 2)
        r.groupBy = "Day"; r.groupInterval = "quarter"; r.hideDetails = false; r.columns = [ReportColumn(field: "Day", header: "Day")]
        XCTAssertEqual(try ReportEngine.layout(project: p, report: r).filter { $0.kind == .groupHeader }.map { $0.cells[0] }, ["Day: 2025 Q1", "Day: 2025 Q2"])
        XCTAssertEqual(ReportDef.from(json: #"{"recordSource":"S"}"#).groupInterval, "")        // old reports still load
    }

    func testInputMasksAndCaptions() throws {
        XCTAssertEqual(InputMask.apply("5551234567", mask: "(000) 000-0000"), "(555) 123-4567")
        XCTAssertEqual(InputMask.apply("(555) 123-4567", mask: "(000) 000-0000"), "(555) 123-4567")
        XCTAssertNil(InputMask.apply("555123", mask: "(000) 000-0000"))                       // required digits missing
        XCTAssertNil(InputMask.apply("55a1234567", mask: "(000) 000-0000"))
        XCTAssertEqual(InputMask.apply("ab12", mask: ">LL00"), "AB12"); XCTAssertEqual(InputMask.apply("AB12", mask: "<LL00"), "ab12")
        XCTAssertEqual(InputMask.apply("12", mask: "00999"), "12"); XCTAssertEqual(InputMask.apply("12345", mask: "00999"), "12345")
        XCTAssertEqual(InputMask.apply("20260115", mask: "0000\\-00\\-00;0;_"), "2026-01-15")
        XCTAssertEqual(InputMask.apply("anything", mask: ""), "anything")
        let p = try Project(url: FileManager.default.temporaryDirectory.appendingPathComponent("accmask-\(UUID().uuidString).sqlite"))
        var f = FieldDef(name: "Phone", type: .shortText); f.inputMask = "(000) 000-0000"; f.caption = "Telephone"
        try p.createTable(TableDef(name: "P", fields: [FieldDef(name: "ID", type: .autoNumber, isPrimaryKey: true), f]))
        let td = try TableData(project: p, table: "P")
        _ = try td.insert(["Phone": "5551234567"]); XCTAssertEqual(try p.db.scalar("SELECT Phone FROM P").description, "(555) 123-4567")
        XCTAssertThrowsError(try td.insert(["Phone": "12"]))
        XCTAssertEqual(try p.loadTable("P").fields[1].caption, "Telephone")
        // startup form / AutoExec settings persist
        p.startupForm = "Main"; XCTAssertEqual(p.startupForm, "Main"); p.startupForm = nil; XCTAssertNil(p.startupForm)
    }

    func testFilterByFormCriteria() throws {
        let db = try accessDB()
        func rows(_ c: String) throws -> [String] { try db.query("SELECT Name FROM Emp WHERE \(c) ORDER BY ID").rows.map { $0[0].description } }
        XCTAssertEqual(try rows(AccessSQL.criteria(field: "Dept", text: "Sales")), ["Ann Lee", "Cy Dunn"])
        XCTAssertEqual(try rows(AccessSQL.criteria(field: "Name", text: "B*")), ["Bob Ray"])
        XCTAssertEqual(try rows(AccessSQL.criteria(field: "Salary", text: ">45000")), ["Ann Lee"])
        XCTAssertEqual(try rows(AccessSQL.criteria(field: "Dept", text: "\"Ops\" Or \"HR\"")), ["Bob Ray"])
        XCTAssertEqual(try rows(AccessSQL.criteria(field: "Salary", text: "Is Null")), ["Cy Dunn"])
        XCTAssertEqual(try rows(AccessSQL.criteria(field: "Salary", text: "Between 40000 And 60000")), ["Ann Lee", "Bob Ray"])
        XCTAssertEqual(try rows(AccessSQL.criteria(field: "Hired", text: "1/1/2021")), [])
        XCTAssertEqual(try rows(AccessSQL.criteria(field: "Active", text: "1")), ["Ann Lee", "Cy Dunn"])
    }

    func testReportPageBreaksAndPDF() throws {
        let p = try Project(url: FileManager.default.temporaryDirectory.appendingPathComponent("accpb-\(UUID().uuidString).sqlite"))
        try p.createTable(TableDef(name: "S", fields: [FieldDef(name: "ID", type: .autoNumber, isPrimaryKey: true), FieldDef(name: "G", type: .shortText), FieldDef(name: "V", type: .integer)]))
        try p.db.execute("INSERT INTO S(G,V) VALUES ('a',1),('a',2),('b',3),('c',4)")
        var r = ReportDef(); r.recordSource = "S"; r.groupBy = "G"; r.columns = [ReportColumn(field: "G", header: "G"), ReportColumn(field: "V", header: "V")]
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("pb-\(UUID().uuidString).pdf")
        XCTAssertEqual(try ReportEngine.renderPDF(project: p, report: r, to: url), 1)
        r.pageBreakAfterGroup = true
        XCTAssertEqual(try ReportEngine.layout(project: p, report: r).filter { $0.kind == .pageBreak }.count, 2)
        XCTAssertEqual(try ReportEngine.renderPDF(project: p, report: r, to: url), 3)          // one page per group
        XCTAssertEqual(ReportDef.from(json: #"{"recordSource":"S"}"#).pageBreakAfterGroup, false)
    }

    func testReportTwoLevelGrouping() throws {
        let p = try Project(url: FileManager.default.temporaryDirectory.appendingPathComponent("accg2-\(UUID().uuidString).sqlite"))
        try p.createTable(TableDef(name: "S", fields: [FieldDef(name: "ID", type: .autoNumber, isPrimaryKey: true), FieldDef(name: "Region", type: .shortText), FieldDef(name: "Rep", type: .shortText), FieldDef(name: "Amt", type: .integer)]))
        try p.db.execute("INSERT INTO S(Region,Rep,Amt) VALUES ('East','Ann',1),('East','Bob',2),('East','Ann',4),('West','Cy',8)")
        var r = ReportDef(); r.recordSource = "S"; r.groupBy = "Region"; r.groupBy2 = "Rep"
        r.columns = [ReportColumn(field: "Rep", header: "Rep"), { var c = ReportColumn(field: "Amt", header: "Amt"); c.aggregate = "sum"; return c }()]
        let lines = try ReportEngine.layout(project: p, report: r)
        XCTAssertEqual(lines.filter { $0.kind == .groupHeader }.map { "\($0.level):\($0.cells[0])" }, ["0:Region: East", "1:Rep: Ann", "1:Rep: Bob", "0:Region: West", "1:Rep: Cy"])
        XCTAssertEqual(lines.filter { $0.kind == .groupFooter }.map { "\($0.level):\($0.cells[1])" }, ["1:5.00", "1:2.00", "0:7.00", "1:8.00", "0:8.00"])
        XCTAssertEqual(lines.last?.kind, .grandTotal)
    }

    func vba(_ src: String, project: Project? = nil, host: MacroHost? = nil) throws -> String {
        let p = try project ?? Project(url: FileManager.default.temporaryDirectory.appendingPathComponent("accvba-\(UUID().uuidString).sqlite"))
        let e = ScriptEngine(project: p, host: host); e.consent = { _, _ in true }
        return try e.run(name: "T", source: src)
    }
    func testVBABasics() throws {
        XCTAssertTrue(VBA.looksLikeVBA("Sub Main()\nEnd Sub")); XCTAssertFalse(VBA.looksLikeVBA("// js\nvar x = 1"))
        let out = try vba("""
        ' @permissions read, write, ui
        Option Explicit
        Function Fact(n As Long) As Long
            If n <= 1 Then
                Fact = 1
            Else
                Fact = n * Fact(n - 1)
            End If
        End Function
        Sub Main()
            Dim i As Integer, total As Long, s As String
            For i = 1 To 5
                total = total + i
            Next i
            Debug.Print "sum=" & total
            Debug.Print "fact=" & Fact(5)
            For i = 10 To 1 Step -3: s = s & i & ",": Next i
            Debug.Print s
            Dim k As Integer
            k = 0
            Do While k < 3
                k = k + 1
            Loop
            Debug.Print "k=" & k
            Select Case k
                Case 1, 2: Debug.Print "low"
                Case 3 To 5
                    Debug.Print "mid"
                Case Else
                    Debug.Print "high"
            End Select
            If k = 3 And Not (k > 5) Then Debug.Print "ok" Else Debug.Print "no"
            Debug.Print UCase(Left("hello world", 5)) & "|" & Mid("abcdef", 2, 3) & "|" & InStr("hello", "ll") & "|" & Len("abc")
            Debug.Print IIf(k > 2, "big", "small") & " " & Nz(Null, "dflt")
            Debug.Print "a" Like "A*"
        End Sub
        """)
        XCTAssertEqual(out.components(separatedBy: "\n"), ["sum=15", "fact=120", "10,7,4,1,", "k=3", "mid", "ok", "HELLO|bcd|3|3", "big dflt", "true"])
    }
    func testVBADatabaseAndDoCmd() throws {
        final class H: MacroHost {
            var calls: [String] = []
            func openForm(_ n: String, filter: String) { calls.append("form:" + n) }; func closeForm(_ n: String) {}; func openReport(_ n: String, filter: String) { calls.append("report:" + n) }; func openQuery(_ n: String) {}
            func applyFilter(_ f: String) {}; func goToRecord(_ w: String) {}; func message(_ t: String, title: String) { calls.append("msg:" + t) }; func controlValue(_ n: String) -> String? { nil }
            func setControlValue(_ n: String, _ v: String) {}; func runScript(_ n: String) throws {}
            func openTable(_ name: String) { calls.append("table:" + name) }
        }
        let p = try Project(url: FileManager.default.temporaryDirectory.appendingPathComponent("accvba2-\(UUID().uuidString).sqlite"))
        try p.createTable(TableDef(name: "T", fields: [FieldDef(name: "ID", type: .autoNumber, isPrimaryKey: true), FieldDef(name: "Name", type: .shortText), FieldDef(name: "Qty", type: .integer)]))
        let h = H()
        let out = try vba("""
        ' @permissions read, write, ui
        Sub Main()
            Dim db As Object, rs As Object, total As Long
            Set db = CurrentDb
            db.Execute "INSERT INTO T(Name, Qty) VALUES ('a', 2)"
            DoCmd.RunSQL "INSERT INTO T(Name, Qty) VALUES ('b', 5)"
            Set rs = db.OpenRecordset("SELECT Name, Qty FROM T ORDER BY ID")
            Do While Not rs.EOF
                total = total + rs!Qty
                Debug.Print rs!Name & ":" & rs.Fields("Qty").Value
                rs.MoveNext
            Loop
            rs.Close
            Debug.Print "total=" & total & " n=" & DCount("*", "T") & " max=" & DMax("Qty", "T")
            With rs
            End With
            Dim row As Variant, names As String
            For Each row In CurrentDb.OpenRecordset("SELECT Name FROM T ORDER BY ID")
                names = names & row!Name
            Next row
            Debug.Print "names=" & names
            DoCmd.OpenForm "Orders"
            DoCmd.OpenTable "T"
            MsgBox "Done " & total
        End Sub
        """, project: p, host: h)
        XCTAssertEqual(out.components(separatedBy: "\n"), ["a:2", "b:5", "total=7 n=2 max=5", "names=ab"])
        XCTAssertEqual(h.calls, ["form:Orders", "table:T", "msg:Done 7"])
        // permissions still apply to VBA
        XCTAssertThrowsError(try vba("Sub Main()\n    CurrentDb.Execute \"DELETE FROM T\"\nEnd Sub", project: p))
        XCTAssertThrowsError(try vba("Sub Main()\n  If True Then\nEnd Sub"))       // unclosed If is reported
        // On Error Resume Next swallows the failure of a statement
        XCTAssertEqual(try vba("' @permissions read\nSub Main()\n On Error Resume Next\n CurrentDb.Execute \"DELETE FROM T\"\n Debug.Print \"after\"\nEnd Sub", project: p), "after")
    }


    func testFreeFormReportControls() throws {
        let p = try Project(url: FileManager.default.temporaryDirectory.appendingPathComponent("accfc-\(UUID().uuidString).sqlite"))
        try p.createTable(TableDef(name: "S", fields: [FieldDef(name: "ID", type: .autoNumber, isPrimaryKey: true), FieldDef(name: "V", type: .integer)]))
        try p.db.execute("INSERT INTO S(V) VALUES (3),(4),(5)")
        var r = ReportDef(); r.recordSource = "S"; r.columns = [ReportColumn(field: "V", header: "V")]
        var t = ReportControl(kind: "text", band: "footer", text: "=\"Page \" & [Page] & \" of \" & [Pages] & \" - \" & DSum('V','S') & \" total, \" & [RecordCount] & \" rows\""); t.y = 2
        var l = ReportControl(kind: "line", band: "header"); l.w = 300; l.h = 0; l.y = 4
        r.controls = [t, ReportControl(kind: "label", band: "header", text: "Confidential"), l]
        XCTAssertEqual(ReportEngine.controlText(t, project: p, page: 2, pages: 5, records: 3), "Page 2 of 5 - 12 total, 3 rows")
        XCTAssertEqual(ReportEngine.bandHeight(r, band: "header"), 18); XCTAssertEqual(ReportEngine.bandHeight(r, band: "footer"), 20)
        let back = ReportDef.from(json: r.json()); XCTAssertEqual(back.controls.count, 3); XCTAssertEqual(back.controls[1].text, "Confidential")
        XCTAssertEqual(ReportDef.from(json: #"{"recordSource":"S"}"#).controls.count, 0)
        XCTAssertEqual(try ReportEngine.renderPDF(project: p, report: r, to: FileManager.default.temporaryDirectory.appendingPathComponent("fc-\(UUID().uuidString).pdf")), 1)
    }

    func testDatabasePasswordLock() throws {
        let p = try Project(url: FileManager.default.temporaryDirectory.appendingPathComponent("accpw-\(UUID().uuidString).sqlite"))
        XCTAssertFalse(p.hasPassword); XCTAssertTrue(p.verifyPassword("anything"))
        try p.setPassword("s3cret")
        XCTAssertTrue(p.hasPassword); XCTAssertTrue(p.verifyPassword("s3cret")); XCTAssertFalse(p.verifyPassword("S3cret")); XCTAssertFalse(p.verifyPassword(""))
        XCTAssertFalse(try p.db.scalar("SELECT json FROM _mx_layout WHERE key='security:password'").description.contains("s3cret"))     // only a salted hash is stored
        try p.setPassword(nil); XCTAssertFalse(p.hasPassword)
    }

    /// Not a real test: with ACCESSMAC_SEED_OUT=<path.accdb> it writes a database used for hand-testing the UI (startup, conditional formatting, events, VBA).
    func testSeedManualTestDatabase() throws {
        guard let out = ProcessInfo.processInfo.environment["ACCESSMAC_SEED_OUT"] else { throw XCTSkip("seed only") }
        try XCTSkipUnless(AccessBridge.isAvailable, AccessBridge.missingReason)
        let url = URL(fileURLWithPath: out); try? FileManager.default.removeItem(at: url)
        let doc = try SampleDatabase.createDocument(at: url, customers: 10, orders: 20); let p = doc.project
        try p.saveObject(.macro, name: "AutoExec", definition: MacroDef(steps: [MacroStep(.messageBox, ["message": "AutoExec ran", "title": "Startup"])]).json())
        try p.saveObject(.macro, name: "Block", definition: MacroDef(steps: [MacroStep(.cancelEvent)]).json())
        var f = FormDef.generate(for: try p.loadTable("Products")); f.title = "Rules Form"
        for i in f.controls.indices where f.controls[i].field == "UnitPrice" { f.controls[i].rules = [ControlRule(expression: "[UnitPrice] > 50", foreColor: "#FFFFFF", backColor: "#C00000", bold: true)]; f.controls[i].format = "Currency" }
        f.events["BeforeUpdate"] = "macro:Block"
        try p.saveObject(.form, name: "Rules Form", definition: f.json())
        p.startupForm = "Rules Form"
        var fr = ReportDef.generate(for: try p.loadTable("Products")); fr.title = "Free Report"
        var l1 = ReportControl(kind: "label", band: "header", text: "CONFIDENTIAL"); l1.x = 30; l1.y = 4; l1.bold = true; l1.color = "#C00000"; l1.w = 160
        var ln = ReportControl(kind: "line", band: "header"); ln.x = 0; ln.y = 26; ln.w = 400; ln.h = 0
        var ft = ReportControl(kind: "text", band: "footer", text: "=\"Printed page \" & [Page] & \" of \" & [Pages]"); ft.x = 0; ft.y = 2; ft.w = 220
        fr.controls = [l1, ln, ft]; try p.saveObject(.report, name: "Free Report", definition: fr.json())
        let csv = url.deletingLastPathComponent().appendingPathComponent("people.csv"); try "Name,City\nAnn,Oslo\nBob,Lima\n".write(to: csv, atomically: true, encoding: .utf8)
        try LinkedTables.link(project: p, url: csv, kind: "csv", table: "People")
        var dr = DatasheetRule(field: "UnitPrice", expression: "[UnitPrice] > 50"); dr.backColor = "#C00000"; dr.foreColor = "#FFFFFF"; dr.bold = true
        try p.setDatasheetRules("Products", [dr, DatasheetRule(field: "", expression: "[Category] = 'Dairy'")])
        try p.saveObject(.module, name: "Hello", definition: "' @permissions read, ui\nOption Explicit\nSub Main()\n    Dim rs As Object\n    Set rs = CurrentDb.OpenRecordset(\"SELECT COUNT(*) AS n FROM Products\")\n    MsgBox \"Products: \" & rs!n\nEnd Sub\n")
        if let lab = ProcessInfo.processInfo.environment["ACCESSMAC_LABELS_OUT"] { try LabelEngine.renderPDF(project: p, table: "Customers", template: "[Company]\n[Contact]\n[Country]", sheet: LabelSheet.all[0], to: URL(fileURLWithPath: lab)) }
        try doc.save(); try doc.close()
    }

    func testReportRunningSum() throws {
        let p = try Project(url: FileManager.default.temporaryDirectory.appendingPathComponent("accrs-\(UUID().uuidString).sqlite"))
        try p.createTable(TableDef(name: "S", fields: [FieldDef(name: "ID", type: .autoNumber, isPrimaryKey: true), FieldDef(name: "G", type: .shortText), FieldDef(name: "V", type: .integer)]))
        try p.db.execute("INSERT INTO S(G,V) VALUES ('a',1),('a',2),('b',10),('b',20)")
        var r = ReportDef(); r.recordSource = "S"; r.groupBy = "G"
        var all = ReportColumn(field: "V", header: "All"); all.runningSum = "all"; var grp = ReportColumn(field: "V", header: "Grp"); grp.runningSum = "group"
        r.columns = [ReportColumn(field: "G", header: "G"), all, grp]
        let d = try ReportEngine.layout(project: p, report: r).filter { $0.kind == .detail }
        XCTAssertEqual(d.map { $0.cells[1] }, ["1", "3", "13", "33"]); XCTAssertEqual(d.map { $0.cells[2] }, ["1", "3", "10", "30"])
        XCTAssertEqual(ReportDef.from(json: #"{"columns":[{"field":"V"}]}"#).columns.first?.runningSum, "")
    }

    func testDatasheetConditionalFormattingRules() throws {
        let p = try Project(url: FileManager.default.temporaryDirectory.appendingPathComponent("accdr-\(UUID().uuidString).sqlite"))
        try p.createTable(TableDef(name: "T", fields: [FieldDef(name: "ID", type: .autoNumber, isPrimaryKey: true), FieldDef(name: "Price", type: .double), FieldDef(name: "Email", type: .shortText)]))
        try p.db.execute("INSERT INTO T(Price,Email) VALUES (10,'a@x'),(60,NULL),(80,'c@x')")
        var r1 = DatasheetRule(field: "Price", expression: "[Price] > 50"); r1.backColor = "#FF0000"
        let r2 = DatasheetRule(field: "", expression: "IsNull([Email])")
        try p.setDatasheetRules("T", [r1, r2, DatasheetRule(expression: "   ")])
        let rules = p.datasheetRules("T"); XCTAssertEqual(rules.count, 2)
        let hits = p.evaluateDatasheetRules("T", rules: rules, rowids: [1, 2, 3])
        XCTAssertEqual(hits[1], [false, false]); XCTAssertEqual(hits[2], [true, true]); XCTAssertEqual(hits[3], [true, false])
        try p.setDatasheetRules("T", []); XCTAssertTrue(p.datasheetRules("T").isEmpty)
    }

    func testReportOverTempViewForQueryPrinting() throws {
        let p = try Project(url: FileManager.default.temporaryDirectory.appendingPathComponent("accpr-\(UUID().uuidString).sqlite"))
        try p.createTable(TableDef(name: "S", fields: [FieldDef(name: "ID", type: .autoNumber, isPrimaryKey: true), FieldDef(name: "V", type: .integer)]))
        try p.db.execute("INSERT INTO S(V) VALUES (1),(2),(3)")
        try p.db.execute("CREATE TEMP VIEW \"_print_q\" AS SELECT V, V*2 AS Twice FROM S")
        var r = ReportDef(); r.recordSource = "_print_q"; r.columns = [ReportColumn(field: "V", header: "V"), ReportColumn(field: "Twice", header: "Twice")]
        let lines = try ReportEngine.layout(project: p, report: r)
        XCTAssertEqual(lines.filter { $0.kind == .detail }.map { $0.cells }, [["1", "2"], ["2", "4"], ["3", "6"]])
    }

    func testInsertFieldKeepsDataAndOrder() throws {
        let p = try Project(url: FileManager.default.temporaryDirectory.appendingPathComponent("accins-\(UUID().uuidString).sqlite"))
        try p.createTable(TableDef(name: "T", fields: [FieldDef(name: "ID", type: .autoNumber, isPrimaryKey: true), FieldDef(name: "A", type: .shortText), FieldDef(name: "B", type: .integer)]))
        try p.db.execute("INSERT INTO T(A,B) VALUES ('x',1),('y',2)")
        var d = try p.loadTable("T"); d.fields.insert(FieldDef(name: "Field1", type: .shortText), at: 2); try p.alterTable("T", to: d)
        XCTAssertEqual(try p.loadTable("T").fields.map(\.name), ["ID", "A", "Field1", "B"])
        XCTAssertEqual(try p.db.query("SELECT A, B FROM T ORDER BY ID").rows.map { $0.map(\.description) }, [["x", "1"], ["y", "2"]])
    }

    func testAttachmentFields() throws {
        let blob = AttachmentCodec.encode(name: "notes.txt", data: Data("hello\nworld".utf8))
        let back = AttachmentCodec.decode(blob); XCTAssertEqual(back?.name, "notes.txt"); XCTAssertEqual(String(data: back!.data, encoding: .utf8), "hello\nworld")
        XCTAssertTrue(AttachmentCodec.describe(blob).contains("notes.txt")); XCTAssertNil(AttachmentCodec.decode(Data("plain".utf8)))
        let p = try Project(url: FileManager.default.temporaryDirectory.appendingPathComponent("accatt-\(UUID().uuidString).sqlite"))
        try p.createTable(TableDef(name: "T", fields: [FieldDef(name: "ID", type: .autoNumber, isPrimaryKey: true), FieldDef(name: "File", type: .attachment)]))
        try p.db.execute("INSERT INTO T DEFAULT VALUES")
        let td = try TableData(project: p, table: "T")
        try td.updateBlob(rowid: 1, field: "File", data: blob)
        guard case .blob(let stored) = try p.db.scalar("SELECT File FROM T") else { return XCTFail("not a blob") }
        XCTAssertEqual(AttachmentCodec.decode(stored)?.name, "notes.txt")
        try td.updateBlob(rowid: 1, field: "File", data: nil); XCTAssertTrue(try p.db.scalar("SELECT File FROM T").isNull)
        XCTAssertThrowsError(try td.updateBlob(rowid: 1, field: "ID", data: blob))
    }

    func testHyperlinkValues() {
        XCTAssertEqual(Hyperlink.parse("Acme#https://acme.com/x#top#tip"), Hyperlink.Parts(display: "Acme", address: "https://acme.com/x", subAddress: "top", tip: "tip"))
        XCTAssertEqual(Hyperlink.parse("Acme##").display, "Acme")
        XCTAssertEqual(Hyperlink.parse("plain@x.org").display, "plain@x.org")
        XCTAssertEqual(Hyperlink.url("ann@example.com")?.absoluteString, "mailto:ann@example.com")
        XCTAssertEqual(Hyperlink.url("Site#www.example.com/a#")?.absoluteString, "https://www.example.com/a")
        XCTAssertEqual(Hyperlink.url("https://example.com")?.scheme, "https")
        XCTAssertEqual(Hyperlink.url("~/Documents/a.pdf")?.isFileURL, true)
        XCTAssertNil(Hyperlink.url("")); XCTAssertNil(Hyperlink.url("just some words"))
    }

    func testTypedQueryParameters() throws {
        XCTAssertEqual(try QueryDef.typedParameter("007", type: "Text", name: "a"), .text("007"))
        XCTAssertEqual(try QueryDef.typedParameter("1,250", type: "Number", name: "a"), .int(1250))
        XCTAssertEqual(try QueryDef.typedParameter("3/5/2026", type: "Date/Time", name: "a"), .text("2026-03-05"))
        XCTAssertEqual(try QueryDef.typedParameter("Yes", type: "Yes/No", name: "a"), .int(1))
        XCTAssertThrowsError(try QueryDef.typedParameter("abc", type: "Number", name: "a")); XCTAssertThrowsError(try QueryDef.typedParameter("nope", type: "Date/Time", name: "d"))
        let p = try Project(url: FileManager.default.temporaryDirectory.appendingPathComponent("accqp-\(UUID().uuidString).sqlite"))
        try p.createTable(TableDef(name: "S", fields: [FieldDef(name: "ID", type: .autoNumber, isPrimaryKey: true), FieldDef(name: "Code", type: .shortText), FieldDef(name: "Day", type: .dateTime)]))
        try p.db.execute("INSERT INTO S(Code,Day) VALUES ('007','2026-03-05'),('7','2026-04-01')")
        var q = QueryDef(); q.rawSQL = "SELECT ID FROM S WHERE Code = [Enter code] AND Day >= [From date]"; q.parameterTypes = ["Enter code": "Text", "From date": "Date/Time"]
        XCTAssertEqual(try QueryRunner(project: p).run(q, parameters: ["Enter code": "007", "From date": "3/1/2026"]).rows.map { $0[0].description }, ["1"])
        let back = try JSONDecoder().decode(QueryDef.self, from: JSONEncoder().encode(q)); XCTAssertEqual(back.parameterTypes["From date"], "Date/Time")
    }

    func testDatasheetLayoutPersistence() throws {
        let p = try Project(url: FileManager.default.temporaryDirectory.appendingPathComponent("accdl-\(UUID().uuidString).sqlite"))
        XCTAssertNil(p.datasheetLayout("T"))
        var l = DatasheetLayout(); l.widths = ["Name": 180, "Qty": 60]; l.hidden = ["Notes"]; l.frozen = ["ID"]; l.rowHeight = 24; l.sortField = "Qty"; l.sortAscending = false
        p.setDatasheetLayout("T", l)
        XCTAssertEqual(p.datasheetLayout("T"), l)
        p.setDatasheetLayout("T", DatasheetLayout()); XCTAssertNil(p.datasheetLayout("T"))      // the default layout stores nothing
        XCTAssertEqual(try JSONDecoder().decode(DatasheetLayout.self, from: Data("{}".utf8)), DatasheetLayout())
    }

    func testExcelWorkbookWithSeveralSheets() throws {
        // build a minimal two-sheet .xlsx by hand: the second sheet is listed first in the workbook, as Excel allows
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("xlsx-\(UUID().uuidString)"); try FileManager.default.createDirectory(at: dir.appendingPathComponent("xl/worksheets"), withIntermediateDirectories: true); try FileManager.default.createDirectory(at: dir.appendingPathComponent("xl/_rels"), withIntermediateDirectories: true)
        try """
        <workbook xmlns="x" xmlns:r="r"><sheets><sheet name="Totals" sheetId="2" r:id="rId2"/><sheet name="People" sheetId="1" r:id="rId1"/></sheets></workbook>
        """.write(to: dir.appendingPathComponent("xl/workbook.xml"), atomically: true, encoding: .utf8)
        try """
        <Relationships><Relationship Id="rId1" Target="worksheets/sheet1.xml"/><Relationship Id="rId2" Target="worksheets/sheet2.xml"/></Relationships>
        """.write(to: dir.appendingPathComponent("xl/_rels/workbook.xml.rels"), atomically: true, encoding: .utf8)
        func sheet(_ rows: [[String]]) -> String { "<worksheet><sheetData>" + rows.enumerated().map { (r, cols) in "<row r=\"\(r + 1)\">" + cols.enumerated().map { (c, v) in "<c r=\"\(Character(UnicodeScalar(65 + c)!))\(r + 1)\" t=\"inlineStr\"><is><t>\(v)</t></is></c>" }.joined() + "</row>" }.joined() + "</sheetData></worksheet>" }
        try sheet([["Name", "City"], ["Ann", "Oslo"]]).write(to: dir.appendingPathComponent("xl/worksheets/sheet1.xml"), atomically: true, encoding: .utf8)
        try sheet([["Region", "Total"], ["East", "10"], ["West", "20"]]).write(to: dir.appendingPathComponent("xl/worksheets/sheet2.xml"), atomically: true, encoding: .utf8)
        let book = FileManager.default.temporaryDirectory.appendingPathComponent("book-\(UUID().uuidString).xlsx")
        let z = Process(); z.currentDirectoryURL = dir; z.executableURL = URL(fileURLWithPath: "/usr/bin/zip"); z.arguments = ["-qr", book.path, "xl"]; try z.run(); z.waitUntilExit()
        XCTAssertEqual(try ImportExport.xlsxSheets(url: book).map(\.name), ["Totals", "People"])
        XCTAssertEqual(try ImportExport.readXLSX(url: book, sheet: "People")[1], ["Ann", "Oslo"])
        XCTAssertEqual(try ImportExport.readXLSX(url: book).count, 3)                       // no sheet named: the first one in tab order
        let p = try Project(url: FileManager.default.temporaryDirectory.appendingPathComponent("accxs-\(UUID().uuidString).sqlite"))
        XCTAssertEqual(try ImportExport.importXLSX(project: p, url: book, table: "Tot", sheet: "Totals"), 2)
        XCTAssertEqual(try LinkedTables.link(project: p, url: book, kind: "xlsx", source: "People", table: "Ppl"), 1)
        XCTAssertEqual(try p.loadTable("Ppl").fields.map(\.name), ["Name", "City"])
    }

    func testThemesAndDataEntryProperties() throws {
        var f = FormDef(); f.controls = [ControlDef(type: .label, name: "L", caption: "x"), ControlDef(type: .textBox, name: "T", field: "A")]
        f.apply(theme: DesignTheme.named("ion")!)
        XCTAssertEqual(f.theme, "Ion"); XCTAssertEqual(f.bandColor, "#F2D4D6"); XCTAssertEqual(f.controls[0].foreColor, "#8E1B25"); XCTAssertEqual(f.controls[1].borderColor, "#C9858B")
        var r = ReportDef(); r.apply(theme: DesignTheme.named("Facet")!); XCTAssertEqual(r.titleColor, "#3B6B34")
        f.dataEntry = true; let back = try JSONDecoder().decode(FormDef.self, from: JSONEncoder().encode(f)); XCTAssertTrue(back.dataEntry); XCTAssertEqual(back.theme, "Ion")
        let old = FormDef.from(json: #"{"recordSource":"S"}"#); XCTAssertFalse(old.dataEntry); XCTAssertEqual(old.bandColor, "#D5DBE6")
        XCTAssertEqual(ReportDef.from(json: #"{"recordSource":"S"}"#).bandColor, "#D5DBE6"); XCTAssertEqual(DesignTheme.all.count, 6)
    }

    func testDateAndCustomDisplayFormats() {
        XCTAssertEqual(NumberFormat.apply("2026-03-05", format: "Short Date"), "3/5/2026")
        XCTAssertEqual(NumberFormat.apply("2026-03-05", format: "Long Date"), "Thursday, March 5, 2026")
        XCTAssertEqual(NumberFormat.apply("2026-03-05 14:30:00", format: "Short Time"), "14:30")
        XCTAssertEqual(NumberFormat.apply("not a date", format: "Short Date"), "not a date")
        XCTAssertEqual(NumberFormat.apply("1", format: "Yes/No"), "Yes"); XCTAssertEqual(NumberFormat.apply("0", format: "On/Off"), "Off")
        XCTAssertEqual(NumberFormat.apply("2026-03-05", format: "dd/mm/yyyy"), "05/03/2026"); XCTAssertEqual(NumberFormat.apply("0.256", format: "0.0%"), "25.6%")
        XCTAssertEqual(NumberFormat.apply("1234.5", format: "Currency"), "$1,234.50")      // existing behaviour unchanged
    }

    func testMailingLabels() throws {
        XCTAssertEqual(LabelEngine.text(template: "[Name]\n[Street]\n[City], [Zip]\n[Missing]", columns: ["Name", "Street", "City", "Zip"], row: [.text("Ann Lee"), .null, .text("Oslo"), .text("0150")]), ["Ann Lee", "Oslo, 0150", "[Missing]"])
        let s = LabelSheet.all[0]; XCTAssertEqual(s.perPage, 30)
        XCTAssertEqual(LabelEngine.pageCount(records: 30, sheet: s), 1); XCTAssertEqual(LabelEngine.pageCount(records: 31, sheet: s), 2); XCTAssertEqual(LabelEngine.pageCount(records: 30, sheet: s, skip: 5), 2); XCTAssertEqual(LabelEngine.pageCount(records: 0, sheet: s), 1)
        let p = try Project(url: FileManager.default.temporaryDirectory.appendingPathComponent("acclb-\(UUID().uuidString).sqlite"))
        try p.createTable(TableDef(name: "P", fields: [FieldDef(name: "ID", type: .autoNumber, isPrimaryKey: true), FieldDef(name: "Name", type: .shortText), FieldDef(name: "Country", type: .shortText)]))
        for i in 1...65 { try p.db.execute("INSERT INTO P(Name, Country) VALUES (?, ?)", [.text("Person \(i)"), .text(i % 2 == 0 ? "UK" : "US")]) }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("labels-\(UUID().uuidString).pdf")
        XCTAssertEqual(try LabelEngine.renderPDF(project: p, table: "P", template: "[Name]\n[Country]", sheet: s, to: url), 3)
        XCTAssertEqual(try LabelEngine.renderPDF(project: p, table: "P", template: "[Name]", sheet: s, filter: "[Country] = 'UK'", to: url), 2)       // 32 UK records
        XCTAssertGreaterThan(try Data(contentsOf: url).count, 500)
    }

    func testDuplicatesAndUnmatchedQueryWizards() throws {
        let p = try Project(url: FileManager.default.temporaryDirectory.appendingPathComponent("accqw-\(UUID().uuidString).sqlite"))
        try p.createTable(TableDef(name: "Cust", fields: [FieldDef(name: "ID", type: .autoNumber, isPrimaryKey: true), FieldDef(name: "Email", type: .shortText), FieldDef(name: "City", type: .shortText)]))
        try p.createTable(TableDef(name: "Orders", fields: [FieldDef(name: "OID", type: .autoNumber, isPrimaryKey: true), FieldDef(name: "CustID", type: .integer)]))
        try p.db.execute("INSERT INTO Cust(Email, City) VALUES ('a@x','Oslo'),('b@x','Lima'),('a@x','Oslo'),('c@x','Rome'),('b@x','Paris')")
        try p.db.execute("INSERT INTO Orders(CustID) VALUES (1),(1),(4)")
        let r = QueryRunner(project: p)
        let dups = try r.execute(sql: QueryWizards.duplicatesSQL(table: "Cust", fields: ["Email"]))
        XCTAssertEqual(dups.rows.map { $0[0].description }, ["1", "3", "2", "5"]); XCTAssertEqual(dups.columns.last, "NumberOfDups"); XCTAssertEqual(dups.rows[0].last?.description, "2")
        XCTAssertEqual(try r.execute(sql: QueryWizards.duplicatesSQL(table: "Cust", fields: ["Email", "City"])).rows.map { $0[0].description }, ["1", "3"])     // both fields must match
        XCTAssertEqual(try r.execute(sql: QueryWizards.unmatchedSQL(table: "Cust", field: "ID", other: "Orders", otherField: "CustID")).rows.map { $0[0].description }, ["2", "3", "5"])
    }

    func testDatabaseProperties() throws {
        let p = try Project(url: FileManager.default.temporaryDirectory.appendingPathComponent("accdp-\(UUID().uuidString).sqlite"))
        XCTAssertEqual(p.properties, DatabaseProperties())
        var d = DatabaseProperties(); d.title = "Sales"; d.author = "Ann"; d.compactOnClose = true
        try p.setProperties(d)
        XCTAssertEqual(p.properties.title, "Sales"); XCTAssertTrue(p.properties.compactOnClose)
    }

    func testReportHTMLExportAndMargins() throws {
        XCTAssertEqual(ReportMargins.preset(for: 72), .wide); XCTAssertNil(ReportMargins.preset(for: 33))
        let p = try Project(url: FileManager.default.temporaryDirectory.appendingPathComponent("accrh-\(UUID().uuidString).sqlite"))
        try p.createTable(TableDef(name: "Items", fields: [FieldDef(name: "ID", type: .autoNumber, isPrimaryKey: true), FieldDef(name: "Name", type: .shortText)]))
        try p.db.execute("INSERT INTO Items(Name) VALUES ('Bolt & Nut'),('<Gear>')")
        var r = ReportDef.generate(for: try p.loadTable("Items")); r.title = "Items Report"; r.margin = 72
        let u = FileManager.default.temporaryDirectory.appendingPathComponent("rep-\(UUID().uuidString).html")
        try ReportEngine.exportHTML(project: p, report: r, to: u)
        let h = try String(contentsOf: u, encoding: .utf8)
        XCTAssertTrue(h.contains("<h1>Items Report</h1>")); XCTAssertTrue(h.contains("Bolt &amp; Nut")); XCTAssertTrue(h.contains("&lt;Gear&gt;")); XCTAssertTrue(h.contains("margin:72px"))
    }

    func testFinancialAndConversionFunctions() throws {
        let db = try SQLiteDB(path: ":memory:"); AccessFunctions.register(on: db)
        func v(_ sql: String) throws -> Double { try db.scalar("SELECT \(sql)").doubleValue ?? .nan }
        XCTAssertEqual(try v("Pmt(0.05/12, 360, 200000)"), -1073.64, accuracy: 0.01)
        XCTAssertEqual(try v("FV(0.06/12, 120, -100)"), 16387.93, accuracy: 0.01)
        XCTAssertEqual(try v("PV(0.08/12, 60, -500)"), 24659.22, accuracy: 0.01)
        XCTAssertEqual(try v("NPer(0.01, -100, 1000)"), 10.59, accuracy: 0.01)
        XCTAssertEqual(try v("Rate(48, -200, 8000)"), 0.007701, accuracy: 0.00001)
        XCTAssertEqual(try v("IPmt(0.1/12, 1, 36, 8000)"), -66.67, accuracy: 0.01)
        XCTAssertEqual(try v("PPmt(0.1/12, 1, 36, 8000) + IPmt(0.1/12, 1, 36, 8000) - Pmt(0.1/12, 36, 8000)"), 0, accuracy: 1e-9)
        XCTAssertEqual(try v("SLN(30000, 7500, 10)"), 2250, accuracy: 0.001)
        XCTAssertEqual(try v("SYD(30000, 7500, 10, 1)"), 4090.91, accuracy: 0.01)
        XCTAssertEqual(try v("DDB(2400, 300, 10, 1)"), 480, accuracy: 0.001)
        XCTAssertEqual(try db.scalar("SELECT StrConv('hello wORLD', 3)").description, "Hello World")
        XCTAssertEqual(try db.scalar("SELECT TypeName(1.5)").description, "Double"); XCTAssertEqual(try db.scalar("SELECT VarType(NULL)").description, "1")
    }

    func testNavigationFormStructure() throws {
        let f = FormDef.navigation(forms: ["Orders", "Customers"])
        let tab = try XCTUnwrap(f.controls.first { $0.type == .tab }); XCTAssertEqual(tab.options, "Orders;Customers")
        let subs = f.controls.filter { $0.type == .subform }; XCTAssertEqual(subs.map(\.page), ["Orders", "Customers"]); XCTAssertEqual(subs.map(\.subformName), ["Orders", "Customers"])
        XCTAssertEqual(FormDef.from(json: try f.json()).controls.count, f.controls.count)
    }

    func testFormatPainterCopiesStyle() {
        var a = ControlDef(type: .textBox, name: "a"); a.bold = true; a.fontSize = 18; a.foreColor = "#C00000"; a.textAlign = "right"; a.format = "Currency"
        var b = ControlDef(type: .textBox, name: "b"); var l = ControlDef(type: .label, name: "l"); l.format = "keep"
        let st = ControlStyle(a); st.apply(to: &b); st.apply(to: &l)
        XCTAssertTrue(b.bold); XCTAssertEqual(b.fontSize, 18); XCTAssertEqual(b.foreColor, "#C00000"); XCTAssertEqual(b.textAlign, "right"); XCTAssertEqual(b.format, "Currency")
        XCTAssertEqual(l.format, "keep"); XCTAssertEqual(l.fontSize, 18)
    }

    func testVBAExtendedLanguage() throws {
        let out = try vba("""
        ' @permissions read
        Option Explicit
        Const LIMIT As Integer = 3
        Private Function Sq(ByVal x As Double) As Double
            Sq = x * x
        End Function
        Sub Main()
            Dim a(1 To 3) As Integer, i As Integer, n As Long
            Dim arr As Variant, c As New Collection, s As String
            arr = Array(10, 20, 30)
            Debug.Print UBound(arr) & "," & LBound(arr)
            i = 0
            Do While i < LIMIT
                i = i + 1
                If i <> 2 Then n = n + i
            Loop
            Debug.Print n
            Do
                n = n - 1
            Loop Until n <= 0
            Debug.Print n
            c.Add "x": c.Add "y"
            Debug.Print c.Count & c.Item(2)
            For Each s In Split("a,b,c", ",")
                Debug.Print UCase(s);
            Next s
            Debug.Print
            Select Case n
                Case Is < 0: Debug.Print "neg"
                Case 0 To 5: Debug.Print "small"
                Case Else: Debug.Print "big"
            End Select
            Debug.Print Sq(1.5), Format(1234.5, "#,##0.00"), Mid("abcdef", 2, 3), Left$("xyz", 2)
            On Error Resume Next
            Dim z As Long
            Err.Raise 11
            Debug.Print Err.Number
            Debug.Print IIf(IsNumeric("12"), "num", "nan"), TypeName(n)
            Dim d As Object: Set d = CreateObject("Scripting.Dictionary")
            d.Add "k", 5: Debug.Print d.Item("k"), d.Exists("k"), d.Count
        End Sub
        """)
        let lines = out.split(separator: "\n").map(String.init)
        XCTAssertEqual(lines, ["2\t0".replacingOccurrences(of: "\t", with: ","), "4", "0", "2y", "ABC", "small", "2.25\t1,234.50\tbcd\txy", "11", "num\tLong", "5\ttrue\t1"])
    }

    func testVBAProbe2() throws {
        let out = try vba("""
        ' @permissions read, write
        Option Explicit
        Dim counter As Long
        Public Type Pt
            X As Long
        End Type
        Function Pow2(ByVal n As Long) As Long
            If n < 0 Then Exit Function
            Pow2 = 2 ^ n
        End Function
        Sub Bump(ByRef v As Long)
            v = v + 1
        End Sub
        Sub Main()
            Dim x As Long: x = 5
            Bump x
            Debug.Print x
            Dim s As String
            s = "a" & vbTab & "b"
            Debug.Print Len(s), s Like "a*b"
            Dim i As Long, t As Double
            For i = 10 To 1 Step -3
                t = t + i
            Next i
            Debug.Print t
            Dim m(1 To 2, 1 To 2) As Long
            m(1, 2) = 7
            m(2, 2) = 9
            Debug.Print m(1, 2) + m(2, 2) - 9
            Dim words() As String
            words = Split("x y z")
            ReDim Preserve words(0 To 3)
            Debug.Print UBound(words)
            With CurrentDb
                .Execute "CREATE TABLE T9(a LONG)"
                .Execute "INSERT INTO T9 VALUES (1),(2)"
                Debug.Print .OpenRecordset("SELECT COUNT(*) AS n FROM T9").Fields("n").Value
            End With
            Debug.Print Pow2(10), 7 \\ 2, 7 Mod 3, Not True, True And False
            Debug.Print Format(Date, "yyyy") = CStr(Year(Date))
            Debug.Print "done"
        End Sub
        """)
        XCTAssertEqual(out.split(separator: "\n").map(String.init), ["6", "3\ttrue", "22", "7", "3", "2", "1024\t3\t1\tfalse\tfalse", "true", "done"])
    }


    func testMacroObjectActions() throws {
        let p = try Project(url: FileManager.default.temporaryDirectory.appendingPathComponent("accmo-\(UUID().uuidString).sqlite"))
        try p.createTable(TableDef(name: "A", fields: [FieldDef(name: "ID", type: .autoNumber, isPrimaryKey: true), FieldDef(name: "N", type: .shortText)]))
        try p.db.execute("INSERT INTO A(N) VALUES ('x'),('y')")
        try p.saveObject(.form, name: "F1", definition: FormDef().json())
        let m = MacroEngine(project: p)
        try m.run(MacroDef(steps: [
            MacroStep(.copyObject, ["type": "Table", "source": "A", "destination": "B"]), MacroStep(.copyObject, ["type": "Form", "source": "F1", "destination": "F2"]),
            MacroStep(.renameObject, ["type": "Form", "name": "F2", "newname": "F3"]), MacroStep(.deleteObject, ["type": "Form", "name": "F1"]),
            MacroStep(.setWarnings, ["on": "No"]), MacroStep(.delay, ["seconds": "0"])]))
        XCTAssertEqual(try p.db.scalar("SELECT COUNT(*) FROM B").description, "2")
        XCTAssertEqual(try p.objects(.form).map(\.name), ["F3"]); XCTAssertEqual(m.variables["_warnings"], "off")
    }

    func testFixedWidthAndRTFExport() {
        let rows: [[DBValue]] = [[.int(1), .text("Ann")], [.int(22), .null]]
        XCTAssertEqual(ImportExport.fixedWidthText(headers: ["ID", "Name"], rows: rows), "ID Name\n-- ----\n1  Ann\n22\n")
        let r = ImportExport.rtfDocument(headers: ["A"], rows: [[.text("x{y}\\é")]], title: "T")
        XCTAssertTrue(r.hasPrefix("{\\rtf1")); XCTAssertTrue(r.contains("x\\{y\\}\\\\\\u233?")); XCTAssertTrue(r.contains("\\trowd"))
    }

    func testPowerOperatorAndSQLBattery() throws {
        let db = try SQLiteDB(path: ":memory:"); AccessFunctions.register(on: db)
        func v(_ sql: String) throws -> String { try db.scalar(AccessSQL.translate(sql).sql).description }
        XCTAssertEqual(try v("SELECT 2 ^ 10"), "1024"); XCTAssertEqual(try v("SELECT 3^2 + 1"), "10"); XCTAssertEqual(try v("SELECT (1+1)^3"), "8"); XCTAssertEqual(try v("SELECT Abs(-2)^2"), "4"); XCTAssertEqual(try v("SELECT 2^-1"), "0.5")
        XCTAssertEqual(try v("SELECT 'a^b'"), "a^b")
    }

    func testTableLevelValidationAndCompositeIndex() throws {
        let p = try Project(url: FileManager.default.temporaryDirectory.appendingPathComponent("acctp-\(UUID().uuidString).sqlite"))
        try p.createTable(TableDef(name: "Ev", fields: [FieldDef(name: "ID", type: .autoNumber, isPrimaryKey: true), FieldDef(name: "Start", type: .integer), FieldDef(name: "Stop", type: .integer), FieldDef(name: "Room", type: .shortText)]))
        var tp = TableProperties(); tp.validationRule = "[Stop] >= [Start]"; tp.validationText = "Stop must not be before Start."
        tp.indexes = [CompositeIndex(name: "RoomSlot", fields: ["Room", "Start"], unique: true)]
        try p.setTableProperties("Ev", tp)
        let td = try TableData(project: p, table: "Ev")
        _ = try td.insert(["Start": "1", "Stop": "5", "Room": "A"])
        XCTAssertThrowsError(try td.insert(["Start": "9", "Stop": "2", "Room": "B"])) { XCTAssertEqual(($0 as? DBError)?.message, "Stop must not be before Start.") }
        XCTAssertEqual(try p.db.scalar("SELECT COUNT(*) FROM Ev").description, "1")
        XCTAssertThrowsError(try td.insert(["Start": "1", "Stop": "7", "Room": "A"]))     // composite unique index
        let id = try td.insert(["Start": "2", "Stop": "3", "Room": "A"])
        XCTAssertThrowsError(try td.update(rowid: id, field: "Stop", text: "1"))
        XCTAssertEqual(try p.db.scalar("SELECT Stop FROM Ev WHERE ID=?", [.int(id)]).description, "3")
        XCTAssertEqual(p.tableProperties("Ev").indexes.first?.fields, ["Room", "Start"])
        XCTAssertEqual(TableProperties.parseIndexes(p.tableProperties("Ev").indexText), tp.indexes)
        tp.indexes = []; try p.setTableProperties("Ev", tp)
        _ = try TableData(project: p, table: "Ev").insert(["Start": "1", "Stop": "9", "Room": "A"])
    }

    func testAllowZeroLength() throws {
        let p = try Project(url: FileManager.default.temporaryDirectory.appendingPathComponent("acczl-\(UUID().uuidString).sqlite"))
        var a = FieldDef(name: "A", type: .shortText); a.allowZeroLength = true
        var b = FieldDef(name: "B", type: .shortText); b.allowZeroLength = false
        try p.createTable(TableDef(name: "Z", fields: [FieldDef(name: "ID", type: .autoNumber, isPrimaryKey: true), a, b]))
        let td = try TableData(project: p, table: "Z")
        let id = try td.insert(["A": "\"\"", "B": "x"])
        XCTAssertEqual(try p.db.scalar("SELECT length(A) FROM Z WHERE ID=?", [.int(id)]).description, "0"); XCTAssertFalse(try p.db.scalar("SELECT A FROM Z WHERE ID=?", [.int(id)]).isNull)
        XCTAssertThrowsError(try td.update(rowid: id, field: "B", text: "\"\""))
        try td.update(rowid: id, field: "A", text: ""); XCTAssertTrue(try p.db.scalar("SELECT A FROM Z WHERE ID=?", [.int(id)]).isNull)
    }

    func testReportPageTextTokens() {
        var r = ReportDef(); r.title = "Sales"
        XCTAssertEqual(r.expandPageText("[Title]: page [Page]/[Pages]", page: 2, pages: 5), "Sales: page 2/5")
        XCTAssertEqual(r.pageFooterText, "Page [Page] of [Pages]")
        r.pageHeaderText = "Draft"; XCTAssertEqual(ReportDef.from(json: r.json()).pageHeaderText, "Draft")
        XCTAssertEqual(ReportDef.from(json: "{\"title\":\"Old\"}").pageFooterText, "Page [Page] of [Pages]")
    }

    func testPasteAppend() throws {
        let p = try Project(url: FileManager.default.temporaryDirectory.appendingPathComponent("accpa-\(UUID().uuidString).sqlite"))
        try p.createTable(TableDef(name: "P", fields: [FieldDef(name: "ID", type: .autoNumber, isPrimaryKey: true), FieldDef(name: "Name", type: .shortText), FieldDef(name: "Qty", type: .integer)]))
        let td = try TableData(project: p, table: "P")
        XCTAssertEqual(try td.pasteAppend(text: "Ann\t3\nBob\t4\n"), 2)
        XCTAssertEqual(try td.pasteAppend(text: "Qty\tName\n9\tCy\n"), 1)          // header row maps columns by name
        XCTAssertEqual(try p.db.query("SELECT Name, Qty FROM P ORDER BY ID").rows.map { "\($0[0])=\($0[1])" }, ["Ann=3", "Bob=4", "Cy=9"])
        XCTAssertThrowsError(try td.pasteAppend(text: "Dee\tnotanumber"))
        XCTAssertEqual(try p.db.scalar("SELECT COUNT(*) FROM P").description, "3")
    }

    func testCopyObjectGuardsDuplicates() throws {
        let p = try Project(url: FileManager.default.temporaryDirectory.appendingPathComponent("acccp-\(UUID().uuidString).sqlite"))
        try p.saveObject(.report, name: "R", definition: ReportDef().json())
        try p.copyObject(.report, "R", "R2"); XCTAssertEqual(try p.objects(.report).map(\.name).sorted(), ["R", "R2"])
        XCTAssertThrowsError(try p.copyObject(.report, "R", "R2")); XCTAssertThrowsError(try p.copyObject(.report, "Nope", "X")); XCTAssertThrowsError(try p.copyObject(.report, "R", "  "))
    }

    func testAccessSQLResultBattery() throws {
        let p = try Project(url: FileManager.default.temporaryDirectory.appendingPathComponent("accsb-\(UUID().uuidString).sqlite"))
        try p.createTable(TableDef(name: "Emp", fields: [FieldDef(name: "ID", type: .autoNumber, isPrimaryKey: true), FieldDef(name: "Name", type: .shortText), FieldDef(name: "Dept", type: .shortText), FieldDef(name: "Pay", type: .currency), FieldDef(name: "Hired", type: .dateTime)]))
        try p.db.execute("INSERT INTO Emp(Name,Dept,Pay,Hired) VALUES ('Ann','IT',5000,'2020-03-01'),('Bob','IT',4000,'2021-07-15'),('Cy','HR',3000,'2019-01-10'),('Di','HR',3500,'2022-11-30'),('Ed',NULL,1000,NULL)")
        let r = QueryRunner(project: p)
        func col(_ sql: String) throws -> [String] { try r.execute(sql: sql).rows.map { $0.map(\.description).joined(separator: "|") } }
        XCTAssertEqual(try col("SELECT TOP 2 Name FROM Emp ORDER BY Pay DESC"), ["Ann", "Bob"])
        XCTAssertEqual(try col("SELECT TOP 40 PERCENT Name FROM Emp ORDER BY Pay DESC"), ["Ann", "Bob"])
        XCTAssertEqual(try col("SELECT Name FROM Emp WHERE Name Like 'A*' OR Name LIKE '?o?'"), ["Ann", "Bob"])
        XCTAssertEqual(try col("SELECT Name FROM Emp WHERE Hired > #1/1/2021#"), ["Bob", "Di"])
        XCTAssertEqual(try col("SELECT TOP 50 PERCENT Name FROM Emp WHERE Pay > ? ORDER BY Pay DESC".replacingOccurrences(of: "?", with: "500")), ["Ann", "Bob", "Di"])
        XCTAssertEqual(try col("SELECT Name & ' (' & Dept & ')' AS L FROM Emp WHERE Dept = 'HR'"), ["Cy (HR)", "Di (HR)"])
        XCTAssertEqual(try col("SELECT Dept, Count(*) AS N FROM Emp GROUP BY Dept HAVING Count(*) > 1 ORDER BY Dept"), ["HR|2", "IT|2"])
        XCTAssertEqual(try col("SELECT Format(Hired,'yyyy') AS Y, Sum(Pay) FROM Emp WHERE Hired Is Not Null GROUP BY Format(Hired,'yyyy') ORDER BY 1"), ["2019|3000", "2020|5000", "2021|4000", "2022|3500"])
        XCTAssertEqual(try col("SELECT Name FROM Emp WHERE Pay > (SELECT Avg(Pay) FROM Emp)"), ["Ann", "Bob", "Di"])
        XCTAssertEqual(try col("SELECT Name, Nz(Dept,'none') FROM Emp WHERE ID = 5"), ["Ed|none"])
        XCTAssertEqual(try col("SELECT DateDiff('yyyy', Hired, #1/1/2023#) FROM Emp WHERE Name='Ann'"), ["3"])
        XCTAssertEqual(try col("SELECT Switch(Pay>4500,'A',Pay>3000,'B',True,'C') FROM Emp ORDER BY ID"), ["A", "B", "C", "B", "C"])
        XCTAssertEqual(try col("SELECT Name FROM Emp WHERE Month(Hired) = 3"), ["Ann"])
        XCTAssertEqual(try col("SELECT Sum(IIf(Dept='IT',Pay,0)) FROM Emp"), ["9000"])
        XCTAssertEqual(try col("SELECT Count(*) FROM (SELECT DISTINCT Dept FROM Emp)"), ["3"])
        XCTAssertEqual(try col("SELECT Name FROM Emp WHERE Name Not Like 'A*' AND Dept Is Not Null ORDER BY ID"), ["Bob", "Cy", "Di"])
        XCTAssertEqual(try col("SELECT DLookup('Name','Emp','ID=2'), DCount('*','Emp'), DSum('Pay','Emp','Dept=\"IT\"') FROM Emp WHERE ID=1"), ["Bob|5|9000"])
        XCTAssertEqual(try col("SELECT Int(Pay/1000), Pay Mod 1000, Pay \\ 1000 FROM Emp WHERE Name='Di'"), ["3|500|3"])
        XCTAssertEqual(try col("SELECT Choose(2,'a','b','c'), IsNull(NULL), Sgn(-4), Abs(-3), Fix(-7/2) FROM Emp WHERE ID=1"), ["b|1|-1|3|-3"])
    }

    func testControlEventsAndTimerPersist() {
        var f = FormDef(); f.timerInterval = 1500; f.events["OnTimer"] = "macro:Tick"
        var c = ControlDef(type: .textBox, name: "t"); c.events = ["AfterUpdate": "macro:A", "OnDblClick": "script:D"]; f.controls = [c]
        let g = FormDef.from(json: f.json())
        XCTAssertEqual(g.timerInterval, 1500); XCTAssertEqual(g.controls.first?.events["OnDblClick"], "script:D"); XCTAssertEqual(g.events["OnTimer"], "macro:Tick")
        XCTAssertEqual(FormDef.from(json: "{\"controls\":[{\"name\":\"x\"}]}").controls.first?.events, [:])
    }

    func testDatasheetFormattingPersists() throws {
        let p = try Project(url: FileManager.default.temporaryDirectory.appendingPathComponent("accdf-\(UUID().uuidString).sqlite"))
        var l = DatasheetLayout(); l.altRows = false; l.gridlines = false; l.bold = true; l.fontSize = 14; l.altColor = "#E8F1FA"
        p.setDatasheetLayout("T", l)
        let g = try XCTUnwrap(p.datasheetLayout("T"))
        XCTAssertEqual(g, l); XCTAssertFalse(g.altRows); XCTAssertEqual(g.fontSize, 14); XCTAssertEqual(g.altColor, "#E8F1FA")
        XCTAssertTrue(DatasheetLayout() == (try JSONDecoder().decode(DatasheetLayout.self, from: Data("{}".utf8))))
    }

    func testNumberFieldSizes() throws {
        let p = try Project(url: FileManager.default.temporaryDirectory.appendingPathComponent("accns-\(UUID().uuidString).sqlite"))
        var b = FieldDef(name: "B", type: .integer); b.numberSize = "Byte"; var s = FieldDef(name: "S", type: .integer); s.numberSize = "Integer"
        try p.createTable(TableDef(name: "N", fields: [FieldDef(name: "ID", type: .autoNumber, isPrimaryKey: true), b, s, FieldDef(name: "L", type: .integer)]))
        let td = try TableData(project: p, table: "N")
        _ = try td.insert(["B": "255", "S": "-32768", "L": "2147483647"])
        XCTAssertThrowsError(try td.insert(["B": "256"])); XCTAssertThrowsError(try td.insert(["B": "-1"])); XCTAssertThrowsError(try td.insert(["S": "32768"])); XCTAssertThrowsError(try td.insert(["L": "2147483648"]))
        XCTAssertEqual(try p.loadTable("N").fields.map(\.numberSize), ["Long Integer", "Byte", "Integer", "Long Integer"])
    }

    func testByteAndIntegerFieldSizesSurviveAccdb() throws {
        try XCTSkipUnless(AccessBridge.isAvailable, AccessBridge.missingReason)
        let d = try docDir(); let file = d.appendingPathComponent("Sizes.accdb")
        let doc = try AccessDocument.create(at: file)
        var b = FieldDef(name: "B", type: .integer); b.numberSize = "Byte"; b.inputMask = "000"; b.caption = "Bee"; var s = FieldDef(name: "S", type: .integer); s.numberSize = "Integer"
        try doc.project.createTable(TableDef(name: "N", fields: [FieldDef(name: "ID", type: .autoNumber, isPrimaryKey: true), b, s]))
        _ = try TableData(project: doc.project, table: "N").insert(["B": "200", "S": "-300"])
        try doc.close()
        let again = try AccessDocument.open(url: file)
        let f = try again.project.loadTable("N").fields
        XCTAssertEqual(f.map(\.numberSize), ["Long Integer", "Byte", "Integer"]); XCTAssertEqual(f[1].inputMask, "000"); XCTAssertEqual(f[1].caption, "Bee")
        XCTAssertEqual(try again.project.db.scalar("SELECT B FROM N").description, "200"); try again.close()
    }

    func testDefaultValueExpressions() throws {
        let p = try Project(url: FileManager.default.temporaryDirectory.appendingPathComponent("accdv-\(UUID().uuidString).sqlite"))
        try p.createTable(TableDef(name: "D", fields: [FieldDef(name: "ID", type: .autoNumber, isPrimaryKey: true),
            FieldDef(name: "Created", type: .dateTime, defaultValue: "Date()"), FieldDef(name: "Stamp", type: .dateTime, defaultValue: "Now()"),
            FieldDef(name: "Status", type: .shortText, defaultValue: "\"Open\""), FieldDef(name: "Qty", type: .integer, defaultValue: "1"), FieldDef(name: "Active", type: .boolean, defaultValue: "True"),
            FieldDef(name: "Pay", type: .currency, defaultValue: "0")]))
        let td = try TableData(project: p, table: "D")
        let id = try td.insert([:])
        let row = try p.db.query("SELECT Created, Stamp, Status, Qty, Active, Pay FROM D WHERE ID=?", [.int(id)]).rows[0].map(\.description)
        let today = { let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; return f.string(from: Date()) }()
        XCTAssertTrue(row[0].hasPrefix(today), row[0]); XCTAssertTrue(row[1].hasPrefix(today), row[1])
        XCTAssertEqual(Array(row[2...]), ["Open", "1", "1", "0"])
    }

    func testAccessStyleValidationRules() throws {
        let p = try Project(url: FileManager.default.temporaryDirectory.appendingPathComponent("accvr-\(UUID().uuidString).sqlite"))
        let rules: [(String, FieldType, String, [String], [String])] = [
            ("Pct", .integer, ">=0 And <=100", ["0", "100", "50"], ["-1", "101"]),
            ("Code", .shortText, "Like \"A*\"", ["Ab", "A"], ["bA"]),
            ("Kind", .shortText, "In (\"x\",\"y\")", ["x", "y"], ["z"]),
            ("Born", .dateTime, ">=#1/1/2000#", ["2001-05-05"], ["1999-12-31"]),
            ("Name", .shortText, "<>\"\"", ["ok"], []),
            ("Qty", .integer, "Is Not Null And <>13", ["1"], ["13"]),
            ("Amt", .currency, "[Amt] > 0", ["0.5"], ["0", "-3"]),
            ("Mail", .shortText, "Like \"*@*.*\"", ["a@b.co"], ["nope"]),
        ]
        for (n, t, rule, good, bad) in rules {
            var f = FieldDef(name: n, type: t); f.validationRule = rule
            try p.createTable(TableDef(name: "V\(n)", fields: [FieldDef(name: "ID", type: .autoNumber, isPrimaryKey: true), f]))
            let td = try TableData(project: p, table: "V\(n)")
            for g in good { XCTAssertNoThrow(try td.insert([n: g]), "\(n) rule \(rule) should accept \(g)") }
            for b in bad { XCTAssertThrowsError(try td.insert([n: b]), "\(n) rule \(rule) should reject \(b)") }
        }
    }

    func testLinkToAnotherAccessDatabase() throws {
        try XCTSkipUnless(AccessBridge.isAvailable, AccessBridge.missingReason)
        let d = try docDir(); let src = d.appendingPathComponent("Source.accdb")
        let sd = try AccessDocument.create(at: src)
        try sd.project.createTable(TableDef(name: "Parts", fields: [FieldDef(name: "ID", type: .autoNumber, isPrimaryKey: true), FieldDef(name: "Part", type: .shortText)]))
        try sd.project.db.execute("INSERT INTO Parts(Part) VALUES ('bolt'),('nut')"); try sd.close()
        XCTAssertTrue(try LinkedTables.accessTables(src).contains("Parts"))
        let p = try Project(url: FileManager.default.temporaryDirectory.appendingPathComponent("acclk-\(UUID().uuidString).sqlite"))
        XCTAssertEqual(try LinkedTables.link(project: p, url: src, kind: "access", source: "Parts", table: "LinkedParts"), 2)
        XCTAssertEqual(try p.db.query("SELECT Part FROM LinkedParts ORDER BY ID").rows.map { $0[0].description }, ["bolt", "nut"])
        let sd2 = try AccessDocument.open(url: src); try sd2.project.db.execute("INSERT INTO Parts(Part) VALUES ('washer')"); try sd2.close()
        XCTAssertEqual(try LinkedTables.refresh(project: p, table: "LinkedParts"), 3)
    }

    func testXLSXExportHasStylesDatesAndRoundTrips() throws {
        let p = try Project(url: FileManager.default.temporaryDirectory.appendingPathComponent("accxl-\(UUID().uuidString).sqlite"))
        try p.createTable(TableDef(name: "X", fields: [FieldDef(name: "ID", type: .autoNumber, isPrimaryKey: true), FieldDef(name: "Name", type: .shortText), FieldDef(name: "On", type: .dateTime), FieldDef(name: "Amt", type: .currency)]))
        try p.db.execute("INSERT INTO X(Name,\"On\",Amt) VALUES ('a&b','2020-01-01',12.5)")
        let u = FileManager.default.temporaryDirectory.appendingPathComponent("x-\(UUID().uuidString).xlsx")
        try ImportExport.exportXLSX(project: p, table: "X", to: u)
        let sheet = String(data: try ImportExport.shellData("/usr/bin/unzip", ["-p", u.path, "xl/worksheets/sheet1.xml"]), encoding: .utf8) ?? ""
        XCTAssertTrue(sheet.contains("<v>43831.0</v>"), sheet)          // 2020-01-01 as an Excel serial
        XCTAssertTrue(sheet.contains("state=\"frozen\"")); XCTAssertTrue(sheet.contains("<autoFilter ref=\"A1:D2\"/>")); XCTAssertTrue(sheet.contains("s=\"3\""))
        let styles = String(data: try ImportExport.shellData("/usr/bin/unzip", ["-p", u.path, "xl/styles.xml"]), encoding: .utf8) ?? ""
        XCTAssertTrue(styles.contains("cellXfs"))
        let back = try ImportExport.readXLSX(url: u)
        XCTAssertEqual(back[0], ["ID", "Name", "On", "Amt"]); XCTAssertEqual(back[1][1], "a&b")
    }

    func testVBAOnErrorGoToHandler() throws {
        let out = try vba("""
        ' @permissions read
        Function Safe(ByVal n As Long) As String
            On Error GoTo Fail
            If n < 0 Then Err.Raise 53, , "negative"
            Safe = "ok " & n
            Exit Function
        Fail:
            Safe = "failed: " & Err.Description & " (" & Err.Number & ")"
        End Function
        Sub Main()
            Debug.Print Safe(3)
            Debug.Print Safe(-1)
            On Error Resume Next
            Err.Raise 7
            Debug.Print Err.Number
            Err.Clear
            Debug.Print Err.Number
        End Sub
        """)
        XCTAssertEqual(out.split(separator: "\n").map(String.init), ["ok 3", "failed: negative (53)", "7", "0"])
    }

    func testDatabaseSplitterWritesThroughToBackEnd() throws {
        try XCTSkipUnless(AccessBridge.isAvailable, AccessBridge.missingReason)
        let d = try docDir(); let front = d.appendingPathComponent("App.accdb"), back = d.appendingPathComponent("App_be.accdb")
        let doc = try AccessDocument.create(at: front)
        try doc.project.createTable(TableDef(name: "Cust", fields: [FieldDef(name: "ID", type: .autoNumber, isPrimaryKey: true), FieldDef(name: "Name", type: .shortText)]))
        try doc.project.createTable(TableDef(name: "Ord", fields: [FieldDef(name: "OID", type: .autoNumber, isPrimaryKey: true), FieldDef(name: "CID", type: .integer), FieldDef(name: "Amt", type: .currency)]))
        try doc.project.addRelationship(Relationship(name: "r", parentTable: "Cust", parentField: "ID", childTable: "Ord", childField: "CID"))
        try doc.project.db.execute("INSERT INTO Cust(Name) VALUES ('Ann'),('Bob')"); try doc.project.db.execute("INSERT INTO Ord(CID,Amt) VALUES (1,9.5)")
        try doc.project.saveObject(.form, name: "F", definition: FormDef().json())
        XCTAssertEqual(try DatabaseSplitter.split(doc, backendURL: back).sorted(), ["Cust", "Ord"])
        XCTAssertTrue(LinkedTables.isWritable(doc.project, "Cust")); XCTAssertEqual(try doc.project.objects(.form).map(\.name), ["F"])
        // an edit through the front end is written to the back end on save
        _ = try TableData(project: doc.project, table: "Cust").insert(["Name": "Cy"])
        XCTAssertTrue(LinkedTables.hasPendingPushes(doc.project)); try doc.close()
        let be = try AccessDocument.open(url: back)
        XCTAssertEqual(try be.project.db.query("SELECT Name FROM Cust ORDER BY ID").rows.map { $0[0].description }, ["Ann", "Bob", "Cy"])
        XCTAssertEqual(try be.project.relationships().count, 1)                       // relationships live in the back end
        XCTAssertThrowsError(try be.project.db.execute("INSERT INTO Ord(CID,Amt) VALUES (99,1)"))   // and are still enforced there
        try be.close()
        let fe = try AccessDocument.open(url: front)
        XCTAssertEqual(try fe.project.db.scalar("SELECT COUNT(*) FROM Cust").description, "3")
        XCTAssertEqual(try fe.project.relationships().count, 0); XCTAssertEqual(LinkedTables.all(fe.project).count, 2)
        try fe.close()
    }

    func testVBADivisionByZeroRaisesError11() throws {
        let out = try vba("""
        ' @permissions read
        Function Div(a As Double, b As Double) As Double
            Div = a / b
        End Function
        Sub Main()
            Dim r As Double
            Debug.Print Div(9, 3), 7 / 2, 1 / 4 / 2, (8 / 2) / 2
            On Error Resume Next
            r = Div(1, 0)
            Debug.Print Err.Number, Err.Description
            Err.Clear
            r = 5 \\ 0
            Debug.Print Err.Number
            On Error GoTo Oops
            r = 10 / (3 - 3)
            Debug.Print "not reached"
            Exit Sub
        Oops:
            Debug.Print "caught " & Err.Number
        End Sub
        """)
        XCTAssertEqual(out.split(separator: "\n").map(String.init), ["3\t3.5\t0.125\t2", "11\tDivision by zero", "11", "caught 11"])
    }

    func testVBAGoToAndLabels() throws {
        let out = try vba("""
        ' @permissions read
        Function Collatz(ByVal n As Long) As Long
            Dim steps As Long
        Again:
            If n = 1 Then GoTo Done
            If n Mod 2 = 0 Then
                n = n / 2
            Else
                n = 3 * n + 1
            End If
            steps = steps + 1
            GoTo Again
        Done:
            Collatz = steps
        End Function
        Sub Main()
            Dim i As Long
            i = 0
        Top:
            i = i + 1
            If i < 3 Then GoTo Top
            Debug.Print i, Collatz(6)
            GoTo Finish
            Debug.Print "skipped"
        Finish:
            Debug.Print "end"
        End Sub
        """)
        XCTAssertEqual(out.split(separator: "\n").map(String.init), ["3\t8", "end"])
    }

    func testVBAClassesAndADO() throws {
        let p = try Project(url: FileManager.default.temporaryDirectory.appendingPathComponent("accvc-\(UUID().uuidString).sqlite"))
        try p.createTable(TableDef(name: "Items", fields: [FieldDef(name: "ID", type: .autoNumber, isPrimaryKey: true), FieldDef(name: "Name", type: .shortText), FieldDef(name: "Qty", type: .integer)]))
        try p.db.execute("INSERT INTO Items(Name,Qty) VALUES ('bolt',5),('nut',7)")
        let out = try vba("""
        ' @permissions read, write
        Class Counter
            Private mCount As Long
            Public Label As String
            Private Sub Class_Initialize()
                mCount = 10
                Label = "ctr"
            End Sub
            Public Property Get Count() As Long
                Count = mCount
            End Property
            Public Property Let Count(ByVal v As Long)
                mCount = v
            End Property
            Public Sub Bump(Optional ByVal by As Long = 1)
                mCount = mCount + by
            End Sub
            Public Function Describe() As String
                Describe = Me.Label & "=" & mCount
            End Function
        End Class

        Sub Main()
            Dim c As New Counter
            c.Bump
            c.Bump 5
            c.count = c.Count * 2
            Debug.Print c.Count, c.Describe()
            Dim d As Counter
            Set d = New Counter
            d.Label = "other"
            Debug.Print d.Describe(), c.Describe()

            Dim conn As ADODB.Connection
            Set conn = CurrentProject.Connection
            Dim rs As New ADODB.Recordset
            rs.Open "Items", conn, adOpenStatic, adLockOptimistic
            rs.AddNew
            rs!Name = "washer"
            rs!Qty = 9
            rs.Update
            rs.MoveFirst
            rs.Edit
            rs.Fields("Qty").Value = rs.Fields("Qty").Value + 100
            rs.Update
            Debug.Print rs.RecordCount
            rs.Close
            Dim r2 As Object
            Set r2 = conn.Execute("SELECT Name, Qty FROM Items WHERE Qty > 50 OR Name Like 'w*' ORDER BY Qty")
            Do While Not r2.EOF
                Debug.Print r2!Name & ":" & r2!Qty
                r2.MoveNext
            Loop
            Dim dr As DAO.Recordset
            Set dr = CurrentDb.OpenRecordset("Items")
            dr.FindFirst "Name = 'nut'"
            dr.Delete
            Debug.Print CurrentDb.OpenRecordset("SELECT COUNT(*) AS n FROM Items").Fields("n").Value
        End Sub
        """, project: p)
        XCTAssertEqual(out.split(separator: "\n").map(String.init), ["32\tctr=32", "other=10\tctr=32", "3", "washer:9", "bolt:105", "2"])
    }


    func testFindEngineModesAndDirection() {
        let g = [["Ann Lee", "lee"], ["Bob", "Leeds"], ["Cy lee", "x"]]
        func t(_ r: Int, _ c: Int) -> String { g[r][c] }
        let any = FindSpec(find: "lee")
        var pos = FindEngine.next(rows: 3, cols: 2, text: t, from: nil, forward: true, spec: any)
        XCTAssertEqual([pos?.row, pos?.col].compactMap { $0 }, [0, 0])
        pos = FindEngine.next(rows: 3, cols: 2, text: t, from: pos, forward: true, spec: any); XCTAssertEqual([pos!.row, pos!.col], [0, 1])
        pos = FindEngine.next(rows: 3, cols: 2, text: t, from: pos, forward: true, spec: any); XCTAssertEqual([pos!.row, pos!.col], [1, 1])
        pos = FindEngine.next(rows: 3, cols: 2, text: t, from: pos, forward: false, spec: any); XCTAssertEqual([pos!.row, pos!.col], [0, 1])
        XCTAssertEqual(FindEngine.next(rows: 3, cols: 2, text: t, from: (2, 0), forward: true, spec: any)?.row, 0)                       // nothing after (2,0): wraps around
        XCTAssertEqual(FindEngine.next(rows: 3, cols: 2, text: t, from: nil, forward: true, spec: FindSpec(find: "lee", match: .whole))?.row, 0)
        XCTAssertEqual(FindEngine.next(rows: 3, cols: 2, text: t, from: nil, forward: true, spec: FindSpec(find: "lee", match: .start, field: 1))?.row, 0)
        XCTAssertNil(FindEngine.next(rows: 3, cols: 2, text: t, from: nil, forward: true, spec: FindSpec(find: "LEE", matchCase: true)))
        XCTAssertEqual(FindSpec(find: "lee", match: .start).replaced("Leeds", with: "X"), "Xds"); XCTAssertEqual(FindSpec(find: "e").replaced("eEe", with: "-"), "---"); XCTAssertEqual(FindSpec(find: "x", match: .whole).replaced("X", with: "yy"), "yy")
    }

    func testReplaceAllHonorsMatchAndValidation() throws {
        let p = try Project(url: FileManager.default.temporaryDirectory.appendingPathComponent("accra-\(UUID().uuidString).sqlite"))
        var code = FieldDef(name: "Code", type: .shortText); code.validationRule = "length(Code) < 6"; code.validationText = "too long"
        try p.createTable(TableDef(name: "R", fields: [FieldDef(name: "ID", type: .autoNumber, isPrimaryKey: true), FieldDef(name: "Name", type: .shortText), code]))
        try p.db.execute("INSERT INTO R(Name,Code) VALUES ('Lee Lee','ab'),('Leeds','lee')")
        let td = try TableData(project: p, table: "R")
        XCTAssertEqual(try td.replaceAll(spec: FindSpec(find: "lee", match: .start, field: 1), with: "X"), 2)
        XCTAssertEqual(try p.db.query("SELECT Name FROM R ORDER BY ID").rows.map { $0[0].description }, ["X Lee", "Xds"])
        XCTAssertThrowsError(try td.replaceAll(spec: FindSpec(find: "ab", match: .whole), with: "toolongvalue"))
    }

    func testVBAModulesShareProceduresAndClassModules() throws {
        let p = try Project(url: FileManager.default.temporaryDirectory.appendingPathComponent("accvm-\(UUID().uuidString).sqlite"))
        try p.saveObject(.module, name: "Shapes", definition: "' @classmodule\nPrivate w As Double\nPublic Property Get Width() As Double\n Width = w\nEnd Property\nPublic Property Let Width(v As Double)\n w = v\nEnd Property\nPublic Function Area() As Double\n Area = w * w\nEnd Function\n")
        try p.saveObject(.module, name: "Helpers", definition: "Function Twice(n As Long) As Long\n Twice = n * 2\nEnd Function\nPrivate Function Hidden() As Long\n Hidden = 1\nEnd Function\n")
        let out = try vba("""
        ' @permissions read
        Sub Main()
            Dim s As New Shapes
            s.width = 4
            Debug.Print twice(s.Area()), s.Width
        End Sub
        """, project: p)
        XCTAssertEqual(out, "32\t4")
    }

    func testVBAFormsObjectModel() throws {
        final class H: MacroHost {
            var values = ["Orders!Qty": "5"]; var sets: [String] = []
            func openForm(_ n: String, filter: String) {}; func closeForm(_ n: String) {}; func openReport(_ n: String, filter: String) {}; func openQuery(_ n: String) {}
            func applyFilter(_ f: String) {}; func goToRecord(_ w: String) {}; func message(_ t: String, title: String) {}; func controlValue(_ n: String) -> String? { nil }
            func setControlValue(_ n: String, _ v: String) {}; func runScript(_ n: String) throws {}
            func formControl(form: String, control: String) -> String? { values["\(form)!\(control)"] }
            func setFormControl(form: String, control: String, value: String) { sets.append("\(form).\(control)=\(value)"); values["\(form)!\(control)"] = value }
        }
        let h = H()
        let out = try vba("""
        ' @permissions ui
        Sub Main()
            Debug.Print Forms!Orders!Qty + 1
            Forms!Orders!Qty = Forms!Orders!Qty * 3
            Forms!Orders!Note.Value = "hi"
            Debug.Print Forms!Orders!Qty.Value
        End Sub
        """, host: h)
        XCTAssertEqual(out, "6\n15"); XCTAssertEqual(h.sets, ["Orders.Qty=15", "Orders.Note=hi"])
    }

    func testVBAGoSubReturnAndDeclareIgnored() throws {
        let out = try vba("""
        ' @permissions read
        Private Declare Function GetTickCount Lib "kernel32" () As Long
        Sub Main()
            Dim n As Long
            n = 1
            GoSub Bump
            GoSub Bump
            Debug.Print n
            Exit Sub
        Bump:
            n = n * 10
            Return
        End Sub
        """)
        XCTAssertEqual(out, "100")
    }

    func testTableAnalyzerSplitsRepeatingFields() throws {
        let p = try Project(url: FileManager.default.temporaryDirectory.appendingPathComponent("accta-\(UUID().uuidString).sqlite"))
        try p.createTable(TableDef(name: "Sales", fields: [FieldDef(name: "ID", type: .autoNumber, isPrimaryKey: true), FieldDef(name: "Item", type: .shortText), FieldDef(name: "Cust", type: .shortText), FieldDef(name: "City", type: .shortText)]))
        try p.db.execute("INSERT INTO Sales(Item,Cust,City) VALUES ('a','Ann','Oslo'),('b','Ann','Oslo'),('c','Bob','Rome'),('d','Bob',NULL),('e','Ann','Oslo')")
        let rep = try TableAnalyzer.repetitionReport(p, table: "Sales"); XCTAssertEqual(rep.first { $0.field == "Cust" }?.distinct, 2)
        XCTAssertEqual(try TableAnalyzer.split(p, table: "Sales", fields: ["Cust", "City"], lookup: "Customer"), 3)
        XCTAssertEqual(try p.loadTable("Sales").fields.map(\.name), ["ID", "Item", "CustomerID"])
        XCTAssertEqual(try p.db.query("SELECT s.Item, c.Cust, c.City FROM Sales s JOIN Customer c ON s.CustomerID = c.CustomerID ORDER BY s.ID").rows.map { $0.map(\.description).joined(separator: "|") }, ["a|Ann|Oslo", "b|Ann|Oslo", "c|Bob|Rome", "d|Bob|", "e|Ann|Oslo"])
        XCTAssertEqual(try p.relationships().count, 1)
        XCTAssertThrowsError(try TableAnalyzer.split(p, table: "Sales", fields: ["ID"], lookup: "X"))
    }

    func testSwitchboardManager() throws {
        let p = try Project(url: FileManager.default.temporaryDirectory.appendingPathComponent("accsw-\(UUID().uuidString).sqlite"))
        try p.createTable(TableDef(name: "Items", fields: [FieldDef(name: "ID", type: .autoNumber, isPrimaryKey: true)]))
        try p.saveObject(.form, name: "Orders", definition: FormDef().json()); try p.saveObject(.report, name: "Sales", definition: ReportDef().json())
        let items = Switchboard.parse("form:Orders, report:Sales = Sales Report, table:Items")
        XCTAssertEqual(items.map(\.label), ["Orders", "Sales Report", "Items"])
        let f = try Switchboard.create(p, items: items)
        XCTAssertEqual(f.controls.filter { $0.type == .button }.map(\.caption), ["Orders", "Sales Report", "Items"])
        let m = MacroDef.from(json: try XCTUnwrap(try p.object(.macro, "Switchboard: Sales Report")).definition); XCTAssertEqual(m.steps.first?.action, .openReport)
        XCTAssertThrowsError(try Switchboard.create(p, name: "S2", items: [Switchboard.Item(kind: .form, name: "Nope")]))
    }

    func testSavedExportAndImportSpecs() throws {
        let p = try Project(url: FileManager.default.temporaryDirectory.appendingPathComponent("accss-\(UUID().uuidString).sqlite"))
        try p.createTable(TableDef(name: "T", fields: [FieldDef(name: "ID", type: .autoNumber, isPrimaryKey: true), FieldDef(name: "N", type: .shortText)]))
        try p.db.execute("INSERT INTO T(N) VALUES ('a'),('b')")
        let f = FileManager.default.temporaryDirectory.appendingPathComponent("spec-\(UUID().uuidString).csv").path
        try SavedSpecs.save(p, export: true, name: "Nightly", format: "csv", table: "T", path: f)
        XCTAssertEqual(SavedSpecs.list(p, export: true), ["Nightly"]); XCTAssertEqual(SavedSpecs.list(p, export: false), [])
        try SavedSpecs.run(p, export: true, name: "Nightly")
        XCTAssertTrue(try String(contentsOfFile: f, encoding: .utf8).contains("a"))
        try p.db.execute("DELETE FROM T")
        try SavedSpecs.save(p, export: false, name: "Reload", format: "csv", table: "T", path: f); try SavedSpecs.run(p, export: false, name: "Reload")
        XCTAssertEqual(try p.db.scalar("SELECT COUNT(*) FROM T").description, "2")
        XCTAssertThrowsError(try SavedSpecs.save(p, export: true, name: "", format: "csv", table: "T", path: f))
    }

    func testRelationshipReportPDF() throws {
        let p = try Project(url: FileManager.default.temporaryDirectory.appendingPathComponent("accrr-\(UUID().uuidString).sqlite"))
        try p.createTable(TableDef(name: "Cust", fields: [FieldDef(name: "ID", type: .autoNumber, isPrimaryKey: true), FieldDef(name: "Name", type: .shortText)]))
        try p.createTable(TableDef(name: "Ord", fields: [FieldDef(name: "OID", type: .autoNumber, isPrimaryKey: true), FieldDef(name: "CID", type: .integer)]))
        try p.addRelationship(Relationship(name: "r", parentTable: "Cust", parentField: "ID", childTable: "Ord", childField: "CID", cascadeDelete: true))
        let u = FileManager.default.temporaryDirectory.appendingPathComponent("rel-\(UUID().uuidString).pdf")
        try RelationshipReport.render(project: p, to: u)
        let d = try Data(contentsOf: u); XCTAssertTrue(d.starts(with: Data("%PDF".utf8))); XCTAssertGreaterThan(d.count, 1500)
        XCTAssertEqual(PDFDocument(url: u)?.pageCount, 1); XCTAssertTrue(PDFDocument(url: u)?.string?.contains("cascade delete") == true)
    }

    func testReportPageBreakEveryNRows() throws {
        let p = try Project(url: FileManager.default.temporaryDirectory.appendingPathComponent("accpb-\(UUID().uuidString).sqlite"))
        try p.createTable(TableDef(name: "I", fields: [FieldDef(name: "ID", type: .autoNumber, isPrimaryKey: true), FieldDef(name: "N", type: .shortText)]))
        for k in 1...7 { try p.db.execute("INSERT INTO I(N) VALUES ('r\(k)')") }
        var r = ReportDef.generate(for: try p.loadTable("I")); r.pageBreakEvery = 3
        let lines = try ReportEngine.layout(project: p, report: r)
        XCTAssertEqual(lines.filter { $0.kind == .pageBreak }.count, 2); XCTAssertEqual(lines.filter { $0.kind == .detail }.count, 7)
        let u = FileManager.default.temporaryDirectory.appendingPathComponent("pb-\(UUID().uuidString).pdf")
        try ReportEngine.renderPDF(project: p, report: r, to: u); XCTAssertGreaterThanOrEqual(PDFDocument(url: u)?.pageCount ?? 0, 3)
        XCTAssertEqual(ReportDef.from(json: r.json()).pageBreakEvery, 3)
    }

    func testPassThroughQueryKeepsSQLUntranslated() throws {
        var q = QueryDef(); q.rawSQL = "SELECT 'a' & 'b' AS ab"; q.passThrough = true
        XCTAssertEqual(try q.generateSQL().sql, q.rawSQL)
        q.passThrough = false; XCTAssertNotEqual(try q.generateSQL().sql, q.rawSQL)
        var d = QueryDef(); d.passThrough = true; XCTAssertTrue(try JSONDecoder().decode(QueryDef.self, from: JSONEncoder().encode(d)).passThrough)
    }

    func testFormatFunctionBatteryProbe() throws {
        let db = try SQLiteDB(path: ":memory:"); AccessFunctions.register(on: db)
        let cases: [(String, String)] = [
            ("Format(1234.567, 'Standard')", "1,234.57"), ("Format(1234.567, 'Fixed')", "1234.57"), ("Format(0.256, 'Percent')", "25.60%"), ("Format(1234.5, 'Currency')", "$1,234.50"),
            ("Format(1234.5, '#,##0.00')", "1,234.50"), ("Format(5, '000')", "005"), ("Format(0.5, '0.0%')", "50.0%"), ("Format(1234567, 'Scientific')", "1.23E+06"),
            ("Format(1, 'Yes/No')", "Yes"), ("Format(0, 'True/False')", "False"), ("Format(1, 'On/Off')", "On"), ("Format(-5, '0;(0)')", "(5)"),
            ("Format('2024-03-05', 'yyyy-mm-dd')", "2024-03-05"), ("Format('2024-03-05', 'Long Date')", "Tuesday, March 5, 2024"), ("Format('2024-03-05', 'Medium Date')", "05-Mar-24"),
            ("Format('2024-03-05', 'Short Date')", "3/5/2024"), ("Format('2024-03-05 14:07:09', 'hh:nn:ss AM/PM')", "02:07:09 PM"), ("Format('2024-03-05 14:07:09', 'Long Time')", "2:07:09 PM"),
            ("Format('2024-03-05', 'dddd')", "Tuesday"), ("Format('2024-03-05', 'mmmm d, yyyy')", "March 5, 2024"), ("Format('abc', '>')", "ABC"), ("Format('ABC', '<')", "abc"),
            ("Format(3.14159, '0.00')", "3.14"), ("Format(1234, '@@@@@@')", "  1234"), ("Format('', 'x')", ""), ("Format('2024-03-05', 'ww')", "10"), ("Format('2024-03-05', 'q')", "1"),
        ]
        var bad: [String] = []
        for (expr, want) in cases { let got = (try? db.scalar("SELECT \(expr)").description) ?? "ERR"; if got != want { bad.append("\(expr) => \(got)  (want \(want))") } }
        XCTAssertTrue(bad.isEmpty, bad.joined(separator: "\n"))
    }

    func testMacroCreateEditLookUpRecord() throws {
        let p = try Project(url: FileManager.default.temporaryDirectory.appendingPathComponent("accmr-\(UUID().uuidString).sqlite"))
        try p.createTable(TableDef(name: "Log", fields: [FieldDef(name: "ID", type: .autoNumber, isPrimaryKey: true), FieldDef(name: "Who", type: .shortText), FieldDef(name: "Qty", type: .integer)]))
        let m = MacroEngine(project: p)
        try m.run(MacroDef(steps: [
            MacroStep(.setVariable, ["name": "who", "value": "Ann"]),
            MacroStep(.createRecord, ["table": "Log", "values": "Who=[who]; Qty=3"]), MacroStep(.createRecord, ["table": "Log", "values": "Who=Bob; Qty=4"]),
            MacroStep(.editRecords, ["table": "Log", "where": "Who = 'Bob'", "values": "Qty=40"]),
            MacroStep(.lookUpRecord, ["table": "Log", "where": "Who = 'Bob'", "field": "Qty", "into": "found"])]))
        XCTAssertEqual(m.variables["found"], "40"); XCTAssertEqual(try p.db.scalar("SELECT COUNT(*) FROM Log").description, "2"); XCTAssertEqual(try p.db.scalar("SELECT Who FROM Log WHERE ID=1").description, "Ann")
    }

    func testRenamingATableAutoCorrectsReferences() throws {
        let p = try Project(url: FileManager.default.temporaryDirectory.appendingPathComponent("accnc-\(UUID().uuidString).sqlite"))
        try p.createTable(TableDef(name: "Cust", fields: [FieldDef(name: "ID", type: .autoNumber, isPrimaryKey: true), FieldDef(name: "Name", type: .shortText)]))
        var f = FormDef(); f.recordSource = "Cust"; try p.saveObject(.form, name: "F", definition: f.json())
        var r = ReportDef(); r.recordSource = "Cust"; try p.saveObject(.report, name: "R", definition: r.json())
        var q = QueryDef(); q.tables = ["Cust"]; q.fields = [QueryField(table: "Cust", field: "Name")]; try p.saveObject(.query, name: "Q", definition: String(data: try JSONEncoder().encode(q), encoding: .utf8)!)
        var q2 = QueryDef(); q2.rawSQL = "SELECT [Cust].Name FROM Cust WHERE Cust.ID > 0 AND Custom = 1"; try p.saveObject(.query, name: "Q2", definition: String(data: try JSONEncoder().encode(q2), encoding: .utf8)!)
        try p.saveObject(.macro, name: "M", definition: MacroDef(steps: [MacroStep(.openTable, ["table": "Cust"]), MacroStep(.runSQL, ["sql": "DELETE FROM Cust"])]).json())
        var dl = DatasheetLayout(); dl.bold = true; p.setDatasheetLayout("Cust", dl)
        try p.renameObject(.table, "Cust", "Customer")
        XCTAssertEqual(FormDef.from(json: try XCTUnwrap(try p.object(.form, "F")).definition).recordSource, "Customer")
        XCTAssertEqual(ReportDef.from(json: try XCTUnwrap(try p.object(.report, "R")).definition).recordSource, "Customer")
        let q1 = try JSONDecoder().decode(QueryDef.self, from: Data(try XCTUnwrap(try p.object(.query, "Q")).definition.utf8)); XCTAssertEqual(q1.tables, ["Customer"]); XCTAssertEqual(q1.fields[0].table, "Customer")
        let raw = try JSONDecoder().decode(QueryDef.self, from: Data(try XCTUnwrap(try p.object(.query, "Q2")).definition.utf8)).rawSQL
        XCTAssertEqual(raw, "SELECT [Customer].Name FROM Customer WHERE Customer.ID > 0 AND Custom = 1")
        let m = MacroDef.from(json: try XCTUnwrap(try p.object(.macro, "M")).definition); XCTAssertEqual(m.steps[0].args["table"], "Customer"); XCTAssertEqual(m.steps[1].args["sql"], "DELETE FROM Customer")
        XCTAssertEqual(p.datasheetLayout("Customer")?.bold, true); XCTAssertNil(p.datasheetLayout("Cust"))
    }

    func testRenamingAFieldAutoCorrectsReferences() throws {
        let p = try Project(url: FileManager.default.temporaryDirectory.appendingPathComponent("accnf-\(UUID().uuidString).sqlite"))
        try p.createTable(TableDef(name: "T", fields: [FieldDef(name: "ID", type: .autoNumber, isPrimaryKey: true), FieldDef(name: "Nme", type: .shortText)]))
        var f = FormDef(); f.recordSource = "T"; f.controls = [ControlDef(type: .textBox, name: "t", field: "Nme"), ControlDef(type: .calculated, name: "c", field: "=Upper([Nme])")]; try p.saveObject(.form, name: "F", definition: f.json())
        var r = ReportDef.generate(for: try p.loadTable("T")); r.sortBy = "Nme"; try p.saveObject(.report, name: "R", definition: r.json())
        var q = QueryDef(); q.tables = ["T"]; q.fields = [QueryField(table: "T", field: "Nme")]; try p.saveObject(.query, name: "Q", definition: String(data: try JSONEncoder().encode(q), encoding: .utf8)!)
        var q2 = QueryDef(); q2.rawSQL = "SELECT T.Nme, T.NmeX FROM T"; try p.saveObject(.query, name: "Q2", definition: String(data: try JSONEncoder().encode(q2), encoding: .utf8)!)
        var d = try p.loadTable("T"); d.fields[1].name = "Name"; try p.alterTable("T", to: d, renames: ["Nme": "Name"])
        let ff = FormDef.from(json: try XCTUnwrap(try p.object(.form, "F")).definition); XCTAssertEqual(ff.controls.map(\.field), ["Name", "=Upper([Name])"])
        let rr = ReportDef.from(json: try XCTUnwrap(try p.object(.report, "R")).definition); XCTAssertEqual(rr.sortBy, "Name"); XCTAssertTrue(rr.columns.contains { $0.field == "Name" })
        XCTAssertEqual(try JSONDecoder().decode(QueryDef.self, from: Data(try XCTUnwrap(try p.object(.query, "Q")).definition.utf8)).fields[0].field, "Name")
        XCTAssertEqual(try JSONDecoder().decode(QueryDef.self, from: Data(try XCTUnwrap(try p.object(.query, "Q2")).definition.utf8)).rawSQL, "SELECT T.Name, T.NmeX FROM T")
    }

    func testAnalyzeAndRenameTablesThatHaveRelationships() throws {
        let p = try Project(url: FileManager.default.temporaryDirectory.appendingPathComponent("accfk-\(UUID().uuidString).sqlite"))
        try p.createTable(TableDef(name: "Cust", fields: [FieldDef(name: "ID", type: .autoNumber, isPrimaryKey: true), FieldDef(name: "Name", type: .shortText), FieldDef(name: "Country", type: .shortText)]))
        try p.createTable(TableDef(name: "Ord", fields: [FieldDef(name: "OID", type: .autoNumber, isPrimaryKey: true), FieldDef(name: "CID", type: .integer)]))
        try p.addRelationship(Relationship(name: "r", parentTable: "Cust", parentField: "ID", childTable: "Ord", childField: "CID"))
        try p.db.execute("INSERT INTO Cust(Name,Country) VALUES ('a','UK'),('b','UK'),('c','FR')"); try p.db.execute("INSERT INTO Ord(CID) VALUES (1),(3)")
        XCTAssertEqual(try TableAnalyzer.split(p, table: "Cust", fields: ["Country"], lookup: "Country"), 2)
        XCTAssertEqual(try p.db.scalar("SELECT COUNT(*) FROM Ord").description, "2")
        try p.renameObject(.table, "Cust", "Customer")
        XCTAssertEqual(try p.db.scalar("SELECT COUNT(*) FROM Ord").description, "2")
        XCTAssertTrue(try p.relationships().contains { $0.parentTable == "Customer" && $0.childTable == "Ord" })
        XCTAssertThrowsError(try p.db.execute("INSERT INTO Ord(CID) VALUES (99)"))        // integrity is enforced again afterwards
    }

    func testAccessDMLProbe() throws {
        let p = try Project(url: FileManager.default.temporaryDirectory.appendingPathComponent("accdml-\(UUID().uuidString).sqlite"))
        try p.createTable(TableDef(name: "A", fields: [FieldDef(name: "ID", type: .autoNumber, isPrimaryKey: true), FieldDef(name: "N", type: .shortText), FieldDef(name: "Qty", type: .integer)]))
        try p.createTable(TableDef(name: "B", fields: [FieldDef(name: "ID", type: .autoNumber, isPrimaryKey: true), FieldDef(name: "AID", type: .integer), FieldDef(name: "Bonus", type: .integer)]))
        try p.db.execute("INSERT INTO A(N,Qty) VALUES ('x',1),('y',2),('z',3)"); try p.db.execute("INSERT INTO B(AID,Bonus) VALUES (1,10),(3,30)")
        let r = QueryRunner(project: p)
        var bad: [String] = []
        func run(_ sql: String, expect: String? = nil, check: String? = nil) {
            do { _ = try r.execute(sql: sql); if let c = check { let got = try r.execute(sql: c).rows.map { $0.map(\.description).joined(separator: ",") }.joined(separator: ";"); if got != expect { bad.append("\(sql) => \(got) (want \(expect ?? ""))") } } }
            catch { bad.append("\(sql) => ERR \((error as? DBError)?.message ?? "\(error)")") }
        }
        run("UPDATE A INNER JOIN B ON A.ID = B.AID SET A.Qty = A.Qty + B.Bonus", expect: "11;2;33", check: "SELECT Qty FROM A ORDER BY ID")
        run("DELETE A.* FROM A INNER JOIN B ON A.ID = B.AID WHERE B.Bonus = 30", expect: "1,x;2,y", check: "SELECT ID,N FROM A ORDER BY ID")
        run("DELETE * FROM B WHERE Bonus = 10", expect: "1", check: "SELECT COUNT(*) FROM B")
        run("INSERT INTO A(N, Qty) SELECT N & '2', Qty FROM A WHERE ID = 1", expect: "3", check: "SELECT COUNT(*) FROM A")
        run("SELECT N, Qty INTO Copy1 FROM A", expect: "3", check: "SELECT COUNT(*) FROM Copy1")
        run("UPDATE A SET N = UCase(N) WHERE Qty > 5", expect: "X;y;X2", check: "SELECT N FROM A ORDER BY ID")
        run("SELECT ID FROM A WHERE N Like '[a-x]*'", expect: "1;4", check: "SELECT ID FROM A WHERE N Like '[a-x]*' ORDER BY ID")
        run("ALTER TABLE A ADD COLUMN Note TEXT(20)", expect: "1", check: "SELECT COUNT(Note) + 1 FROM A")
        run("SELECT A.N FROM A LEFT JOIN B ON A.ID = B.AID WHERE B.ID Is Null AND A.ID = 2", expect: "y", check: "SELECT A.N FROM A LEFT JOIN B ON A.ID = B.AID WHERE B.ID Is Null AND A.ID = 2")
        XCTAssertTrue(bad.isEmpty, bad.joined(separator: "\n"))
    }

    func testLikeCharacterClassesAndDigitWildcard() throws {
        let db = try SQLiteDB(path: ":memory:"); AccessFunctions.register(on: db)
        func hit(_ v: String, _ pat: String) throws -> Bool { try db.scalar(AccessSQL.translate("SELECT '\(v)' Like '\(pat)'").sql).intValue == 1 }
        XCTAssertTrue(try hit("Bob", "[A-C]*")); XCTAssertTrue(try hit("bob", "[A-C]*")); XCTAssertFalse(try hit("Dan", "[A-C]*")); XCTAssertTrue(try hit("Dan", "[!A-C]*"))
        XCTAssertTrue(try hit("A12", "A##")); XCTAssertFalse(try hit("A1x", "A##")); XCTAssertTrue(try hit("cat", "c?t")); XCTAssertTrue(try hit("a*b", "a[*]b"))
        XCTAssertFalse(try hit("Cab", "[!a-c]*"))
    }

    func testReportHideDuplicates() throws {
        let p = try Project(url: FileManager.default.temporaryDirectory.appendingPathComponent("accrh2-\(UUID().uuidString).sqlite"))
        try p.createTable(TableDef(name: "I", fields: [FieldDef(name: "ID", type: .autoNumber, isPrimaryKey: true), FieldDef(name: "Cat", type: .shortText), FieldDef(name: "N", type: .shortText)]))
        try p.db.execute("INSERT INTO I(Cat,N) VALUES ('a','1'),('a','2'),('b','3'),('b','3'),('a','4')")
        var r = ReportDef.generate(for: try p.loadTable("I")); r.sortBy = "ID"
        let ci = try XCTUnwrap(r.columns.firstIndex { $0.field == "Cat" }); r.columns[ci].hideDuplicates = true
        let cats = try ReportEngine.layout(project: p, report: r).filter { $0.kind == .detail }.map { $0.cells[ci] }
        XCTAssertEqual(cats, ["a", "", "b", "", "a"])
        XCTAssertTrue(ReportDef.from(json: r.json()).columns[ci].hideDuplicates)
    }

    func testControlLockedTipAndDefaultPersist() {
        var c = ControlDef(type: .textBox, name: "t", field: "N"); c.locked = true; c.controlTip = "Name"; c.defaultValue = "=Date()"
        var f = FormDef(); f.controls = [c]
        let g = FormDef.from(json: f.json()).controls[0]
        XCTAssertTrue(g.locked); XCTAssertEqual(g.controlTip, "Name"); XCTAssertEqual(g.defaultValue, "=Date()")
        XCTAssertFalse(FormDef.from(json: "{\"controls\":[{\"name\":\"x\"}]}").controls[0].locked)
    }

    func testNumericDisplayHonoursDecimalPlacesAndFormat() {
        var f = FieldDef(name: "X", type: .double)
        XCTAssertNil(f.displayNumber(.real(3.14159)))
        f.decimalPlaces = 1; XCTAssertEqual(f.displayNumber(.real(3.14159)), "3.1")
        f.format = "Standard"; f.decimalPlaces = 0; XCTAssertEqual(f.displayNumber(.real(12345.6)), "12,346")
        f.format = "#,##0.000"; f.decimalPlaces = nil; XCTAssertEqual(f.displayNumber(.real(1234.5)), "1,234.500")
        f.format = "Percent"; XCTAssertEqual(f.displayNumber(.real(0.256)), "25.60%")
        var c = FieldDef(name: "P", type: .currency); XCTAssertEqual(c.displayNumber(.real(1234.5)), "$1,234.50"); c.decimalPlaces = 0; XCTAssertEqual(c.displayNumber(.real(1234.5)), "$1,235")
        XCTAssertEqual(try JSONDecoder().decode(FieldDef.self, from: JSONEncoder().encode(f)).decimalPlaces, nil)
        f.decimalPlaces = 3; XCTAssertEqual(try JSONDecoder().decode(FieldDef.self, from: JSONEncoder().encode(f)).decimalPlaces, 3)
    }

    func testVBAFeatureProbe3() throws {
        func tryRun(_ name: String, _ src: String, _ want: String) -> String? {
            do { let out = try vba("' @permissions read\n" + src); return out == want ? nil : "\(name): got [\(out)] want [\(want)]" } catch { return "\(name): ERR \((error as? DBError)?.message ?? "\(error)")" }
        }
        var bad: [String] = []
        let cases: [(String, String, String)] = [
            ("enum", "Enum Color\n Red = 1\n Green\n Blue = 5\nEnd Enum\nSub Main()\n Debug.Print Red, Green, Blue\nEnd Sub", "1\t2\t5"),
            ("static", "Function Counter() As Long\n Static n As Long\n n = n + 1\n Counter = n\nEnd Function\nSub Main()\n Counter\n Counter\n Debug.Print Counter()\nEnd Sub", "3"),
            ("paramarray", "Function Total(ParamArray v() As Variant) As Long\n Dim i As Long, t As Long\n For i = 0 To UBound(v)\n t = t + v(i)\n Next i\n Total = t\nEnd Function\nSub Main()\n Debug.Print Total(1, 2, 3)\nEnd Sub", "6"),
            ("optional", "Function Greet(Optional ByVal n As String = \"you\") As String\n Greet = \"hi \" & n\nEnd Function\nSub Main()\n Debug.Print Greet(), Greet(\"Bo\")\nEnd Sub", "hi you\thi Bo"),
            ("ismissing", "Function F(Optional x As Variant) As String\n If IsMissing(x) Then F = \"none\" Else F = \"has\"\nEnd Function\nSub Main()\n Debug.Print F(), F(1)\nEnd Sub", "none\thas"),
            ("selectstr", "Sub Main()\n Dim s As String: s = \"b\"\n Select Case s\n Case \"a\", \"c\": Debug.Print \"ac\"\n Case \"b\": Debug.Print \"bee\"\n Case Else: Debug.Print \"?\"\n End Select\nEnd Sub", "bee"),
            ("foreach arr", "Sub Main()\n Dim v As Variant, t As Long\n For Each v In Array(1, 2, 3)\n t = t + v\n Next v\n Debug.Print t\nEnd Sub", "6"),
            ("exitfor", "Sub Main()\n Dim i As Long\n For i = 1 To 10\n If i = 4 Then Exit For\n Next i\n Debug.Print i\nEnd Sub", "4"),
            ("dountil", "Sub Main()\n Dim n As Long\n Do Until n >= 3\n n = n + 1\n Loop\n Debug.Print n\nEnd Sub", "3"),
            ("mid stmt", "Sub Main()\n Dim s As String: s = \"hello\"\n Mid(s, 1, 1) = \"J\"\n Debug.Print s\nEnd Sub", "Jello"),
            ("erase", "Sub Main()\n Dim a(1 To 3) As Long\n a(1) = 5\n Erase a\n Debug.Print a(1)\nEnd Sub", "0"),
            ("public const", "Public Const PI2 As Double = 6.28\nSub Main()\n Debug.Print PI2\nEnd Sub", "6.28"),
            ("string fns", "Sub Main()\n Debug.Print Replace(\"a-b\", \"-\", \"+\"), StrComp(\"a\", \"B\", 1), Left(Trim(\"  xy \"), 1), Format(5, \"00\"), LCase(\"AB\") & UCase(\"cd\")\nEnd Sub", "a+b\t-1\tx\t05\tabCD"),
            ("date fns", "Sub Main()\n Debug.Print Year(DateSerial(2024, 2, 29)), Month(DateAdd(\"m\", 1, DateSerial(2024, 1, 31))), DateDiff(\"d\", DateSerial(2024, 1, 1), DateSerial(2024, 3, 1))\nEnd Sub", "2024\t2\t60"),
            ("with", "Sub Main()\n Dim c As New Collection\n With c\n .Add \"a\"\n .Add \"b\"\n Debug.Print .Count\n End With\nEnd Sub", "2"),
            ("typeof/nothing", "Sub Main()\n Dim o As Object\n Set o = Nothing\n Debug.Print o Is Nothing\nEnd Sub", "true"),
            ("not/xor/eqv", "Sub Main()\n Debug.Print (True Xor False), Not False, 5 Mod 3, 2 ^ 3, 7 \\ 2\nEnd Sub", "true\ttrue\t2\t8\t3"),
            ("function array", "Function Pair() As Variant\n Pair = Array(1, 2)\nEnd Function\nSub Main()\n Dim p As Variant: p = Pair()\n Debug.Print p(0) + p(1)\nEnd Sub", "3"),
            ("ucase$ cstr", "Sub Main()\n Debug.Print CStr(12) & \"x\", CLng(\"7\") + 1, CDbl(\"1.5\") * 2, Int(-2.5), Fix(-2.5), Round(2.567, 1)\nEnd Sub", "12x\t8\t3\t-3\t-2\t2.6"),
            ("instr", "Sub Main()\n Debug.Print InStr(\"hello\", \"l\"), InStr(4, \"hello\", \"l\"), InStrRev(\"hello\", \"l\")\nEnd Sub", "3\t4\t4"),
        ]
        for (n, src, want) in cases { if let b = tryRun(n, src, want) { bad.append(b) } }
        XCTAssertTrue(bad.isEmpty, bad.joined(separator: "\n"))
    }

    func testFixedWidthImport() throws {
        let text = "ID  Name        Qty\n1   Ann Lee      12\n22  Bob           5\n333 Cy Dee     1000\n"
        let tsv = FixedWidth.toTabSeparated(text)
        XCTAssertEqual(tsv.split(separator: "\n").map(String.init), ["ID\tName\tQty", "1\tAnn Lee\t12", "22\tBob\t5", "333\tCy Dee\t1000"])
        XCTAssertEqual(FixedWidth.split("abcdef", breaks: [0, 2, 4]), ["ab", "cd", "ef"])
        let p = try Project(url: FileManager.default.temporaryDirectory.appendingPathComponent("accfw-\(UUID().uuidString).sqlite"))
        let f = FileManager.default.temporaryDirectory.appendingPathComponent("fw-\(UUID().uuidString).tsv"); try tsv.write(to: f, atomically: true, encoding: .utf8)
        XCTAssertEqual(try ImportExport.importDelimited(project: p, url: f, delimiter: "\t", table: "FW"), 3)
        XCTAssertEqual(try p.db.query("SELECT Name FROM FW ORDER BY ID").rows.map { $0[0].description }, ["Ann Lee", "Bob", "Cy Dee"])
    }

    func testReportPercentOfTotal() throws {
        let p = try Project(url: FileManager.default.temporaryDirectory.appendingPathComponent("accpt-\(UUID().uuidString).sqlite"))
        try p.createTable(TableDef(name: "S", fields: [FieldDef(name: "ID", type: .autoNumber, isPrimaryKey: true), FieldDef(name: "Amt", type: .integer)]))
        try p.db.execute("INSERT INTO S(Amt) VALUES (10),(30),(60)")
        var r = ReportDef.generate(for: try p.loadTable("S")); r.sortBy = "ID"
        let ci = try XCTUnwrap(r.columns.firstIndex { $0.field == "Amt" }); r.columns[ci].percentOfTotal = true
        XCTAssertEqual(try ReportEngine.layout(project: p, report: r).filter { $0.kind == .detail }.map { $0.cells[ci] }, ["10.0%", "30.0%", "60.0%"])
    }

    func testMacroForEachRecord() throws {
        let p = try Project(url: FileManager.default.temporaryDirectory.appendingPathComponent("accfe-\(UUID().uuidString).sqlite"))
        try p.createTable(TableDef(name: "Src", fields: [FieldDef(name: "ID", type: .autoNumber, isPrimaryKey: true), FieldDef(name: "N", type: .shortText), FieldDef(name: "Qty", type: .integer)]))
        try p.createTable(TableDef(name: "Dst", fields: [FieldDef(name: "ID", type: .autoNumber, isPrimaryKey: true), FieldDef(name: "Label", type: .shortText)]))
        try p.db.execute("INSERT INTO Src(N,Qty) VALUES ('a',1),('b',5),('c',9)")
        let m = MacroEngine(project: p)
        try m.run(MacroDef(steps: [MacroStep(.forEachRecord, ["table": "Src", "where": "Qty > 2", "order": "Qty"], children: [MacroStep(.createRecord, ["table": "Dst", "values": "Label=[N]-[Qty]"])])]))
        XCTAssertEqual(try p.db.query("SELECT Label FROM Dst ORDER BY ID").rows.map { $0[0].description }, ["b-5", "c-9"])
    }

    func testAccessFunctionCoverage() throws {
        let db = try SQLiteDB(path: ":memory:"); AccessFunctions.register(on: db)
        func v(_ e: String) -> String { (try? db.scalar(AccessSQL.translate("SELECT \(e)").sql).description) ?? "ERR" }
        XCTAssertEqual(v("Left$('abc',2)"), "ab"); XCTAssertEqual(v("Format$(5,'00')"), "05"); XCTAssertEqual(v("Str(5)"), " 5"); XCTAssertEqual(v("Oct(8)"), "10"); XCTAssertEqual(v("Atn(0)"), "0")
        XCTAssertEqual(v("TimeValue('2024-03-05 10:20:30')"), "10:20:30"); XCTAssertEqual(v("Trim$('  x ')"), "x"); XCTAssertNotEqual(v("Timer()"), "ERR"); XCTAssertEqual(v("CDec('1.5')"), "1.5")
        XCTAssertNotEqual(v("Date$()"), "ERR")
    }

    func testRecoveryOnlyOffersUnsavedChanges() throws {
        try XCTSkipUnless(AccessBridge.isAvailable, AccessBridge.missingReason)
        let d = try docDir(); let file = d.appendingPathComponent("Rec.accdb")
        let doc = try AccessDocument.create(at: file)
        try doc.project.createTable(TableDef(name: "T", fields: [FieldDef(name: "ID", type: .autoNumber, isPrimaryKey: true)])); try doc.save()
        doc.project.db.close()                                                      // simulate a crash after a clean save: nothing to recover
        XCTAssertNil(AccessDocument.pendingRecovery(for: file))
        let d2 = try AccessDocument.open(url: file); Thread.sleep(forTimeInterval: 1.3); try d2.project.db.execute("INSERT INTO T DEFAULT VALUES")
        d2.project.db.close()                                                       // crash with unsaved changes: offered
        XCTAssertNotNil(AccessDocument.pendingRecovery(for: file))
        try? FileManager.default.removeItem(at: AccessDocument.workingDir(for: file))
    }

    func testReadOnlyDocumentRejectsWritesAndNeverSaves() throws {
        try XCTSkipUnless(AccessBridge.isAvailable, AccessBridge.missingReason)
        let d = try docDir(); let file = d.appendingPathComponent("RO.accdb")
        let doc = try AccessDocument.create(at: file)
        try doc.project.createTable(TableDef(name: "T", fields: [FieldDef(name: "ID", type: .autoNumber, isPrimaryKey: true), FieldDef(name: "N", type: .shortText)]))
        try doc.project.db.execute("INSERT INTO T(N) VALUES ('keep')"); try doc.close()
        let ro = try AccessDocument.open(url: file); ro.isReadOnly = true; ro.project.db.setReadOnly(true)
        XCTAssertThrowsError(try ro.project.db.execute("INSERT INTO T(N) VALUES ('no')")) { XCTAssertTrue(($0 as? DBError)?.message.contains("read-only") == true) }
        XCTAssertThrowsError(try TableData(project: ro.project, table: "T").insert(["N": "x"]))
        XCTAssertFalse(ro.isDirty); try ro.close()
        let again = try AccessDocument.open(url: file)
        XCTAssertEqual(try again.project.db.scalar("SELECT COUNT(*) FROM T").description, "1"); try again.close()
    }

    func testAdvancedSQLBattery() throws {
        let p = try Project(url: FileManager.default.temporaryDirectory.appendingPathComponent("accadv-\(UUID().uuidString).sqlite"))
        try p.createTable(TableDef(name: "Emp", fields: [FieldDef(name: "ID", type: .autoNumber, isPrimaryKey: true), FieldDef(name: "Name", type: .shortText), FieldDef(name: "Dept", type: .shortText), FieldDef(name: "Pay", type: .currency), FieldDef(name: "Hired", type: .dateTime)]))
        try p.createTable(TableDef(name: "Dept", fields: [FieldDef(name: "Code", type: .shortText, isPrimaryKey: true), FieldDef(name: "Title", type: .shortText)]))
        try p.db.execute("INSERT INTO Emp(Name,Dept,Pay,Hired) VALUES ('Ann','IT',5000,'2020-03-01'),('Bob','IT',4000,'2021-07-15'),('Cy','HR',3000,'2019-01-10'),('Di','HR',3500,'2022-11-30'),('Ed',NULL,1000,NULL)")
        try p.db.execute("INSERT INTO Dept VALUES ('IT','Technology'),('HR','People'),('FN','Finance')")
        let r = QueryRunner(project: p)
        func q(_ sql: String) throws -> String { try r.execute(sql: sql).rows.map { $0.map(\.description).joined(separator: ",") }.joined(separator: ";") }
        var bad: [String] = []
        func chk(_ sql: String, _ want: String) { do { let got = try q(sql); if got != want { bad.append("\(sql) => \(got) (want \(want))") } } catch { bad.append("\(sql) => ERR \((error as? DBError)?.message ?? "\(error)")") } }
        chk("SELECT Name FROM Emp WHERE Pay = (SELECT Max(Pay) FROM Emp)", "Ann")
        chk("SELECT Name FROM Emp AS e WHERE Pay > (SELECT Avg(Pay) FROM Emp WHERE Dept = e.Dept) ORDER BY Name", "Ann;Di")
        chk("SELECT Dept, Sum(Pay) AS Tot FROM Emp GROUP BY Dept HAVING Sum(Pay) > 6000 ORDER BY Dept", "HR,6500;IT,9000")
        chk("SELECT d.Title, Count(e.ID) AS N FROM Dept AS d LEFT JOIN Emp AS e ON d.Code = e.Dept GROUP BY d.Title ORDER BY d.Title", "Finance,0;People,2;Technology,2")
        chk("SELECT Name FROM Emp WHERE Dept IN (SELECT Code FROM Dept WHERE Title Like 'T*') ORDER BY Name", "Ann;Bob")
        chk("SELECT Name FROM Emp WHERE Name Not In ('Ann','Bob') AND Dept Is Not Null ORDER BY Name", "Cy;Di")
        chk("SELECT Name FROM Emp WHERE Hired >= #1/1/2020# AND Hired < #1/1/2022# ORDER BY Hired", "Ann;Bob")
        chk("SELECT Name, IIf(Pay>=4000, IIf(Pay>=5000,'A','B'), 'C') AS G FROM Emp WHERE ID <= 3 ORDER BY ID", "Ann,A;Bob,B;Cy,C")
        chk("SELECT Dept FROM Emp WHERE Dept Is Not Null UNION SELECT Code FROM Dept ORDER BY 1", "FN;HR;IT")
        chk("SELECT TOP 2 Name FROM Emp ORDER BY Pay DESC, Name", "Ann;Bob")
        chk("SELECT Format(Hired, 'yyyy') AS Y, Count(*) AS N FROM Emp WHERE Hired Is Not Null GROUP BY Format(Hired, 'yyyy') ORDER BY 1", "2019,1;2020,1;2021,1;2022,1")
        chk("SELECT Name FROM Emp WHERE Left(Name,1) Between 'B' And 'D' ORDER BY Name", "Bob;Cy;Di")
        chk("SELECT DISTINCTROW Dept FROM Emp WHERE Dept Is Not Null ORDER BY Dept", "HR;IT")
        chk("SELECT Name FROM Emp WHERE Exists (SELECT 1 FROM Dept WHERE Code = Emp.Dept AND Title = 'People') ORDER BY Name", "Cy;Di")
        chk("SELECT Count(*) FROM Emp WHERE Hired Is Null", "1")
        chk("SELECT Name FROM Emp WHERE Year(Hired) = 2021 Or Month(Hired) = 1 ORDER BY Name", "Bob;Cy")
        XCTAssertTrue(bad.isEmpty, bad.joined(separator: "\n"))
    }

    func testImportExportRoundTripBattery() throws {
        let p = try Project(url: FileManager.default.temporaryDirectory.appendingPathComponent("accrt-\(UUID().uuidString).sqlite"))
        try p.createTable(TableDef(name: "T", fields: [FieldDef(name: "ID", type: .autoNumber, isPrimaryKey: true), FieldDef(name: "Name", type: .shortText), FieldDef(name: "Note", type: .longText), FieldDef(name: "Qty", type: .integer), FieldDef(name: "Price", type: .currency), FieldDef(name: "On", type: .dateTime), FieldDef(name: "Ok", type: .boolean)]))
        let t = try TableData(project: p, table: "T")
        _ = try t.insert(["Name": "A, \"quoted\"", "Note": "line1\nline2", "Qty": "3", "Price": "9.5", "On": "2024-03-05", "Ok": "Yes"])
        _ = try t.insert(["Name": "Zoë & <co>", "Note": "tab\tsep", "Qty": "-7", "Price": "0.25", "On": "2020-01-31", "Ok": "No"])
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("rt-\(UUID().uuidString.prefix(6))"); try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        func snapshot(_ table: String) throws -> String { try p.db.query("SELECT Name, Note, Qty, Price, \"On\", Ok FROM \(table) ORDER BY ID").rows.map { $0.map(\.description).joined(separator: "|") }.joined(separator: "\n") }
        let want = try snapshot("T")
        for (fmt, ext) in [("csv", "csv"), ("json", "json"), ("xml", "xml"), ("xlsx", "xlsx")] {
            let u = dir.appendingPathComponent("t.\(ext)"); let tbl = "R_\(fmt)"
            switch fmt {
            case "csv": try ImportExport.exportDelimited(project: p, table: "T", to: u); _ = try ImportExport.importDelimited(project: p, url: u, delimiter: ",", table: tbl)
            case "json": try ImportExport.exportJSON(project: p, table: "T", to: u); _ = try ImportExport.importJSON(project: p, url: u, table: tbl)
            case "xml": try ImportExport.exportXML(project: p, table: "T", to: u); _ = try ImportExport.importXML(project: p, url: u, table: tbl)
            default: try ImportExport.exportXLSX(project: p, table: "T", to: u); _ = try ImportExport.importXLSX(project: p, url: u, table: tbl)
            }
            let got = try snapshot(tbl)
            XCTAssertEqual(got.replacingOccurrences(of: "\r", with: ""), want, "\(fmt) round trip")
        }
    }

    func testReportGroupingTotalsBattery() throws {
        let p = try Project(url: FileManager.default.temporaryDirectory.appendingPathComponent("accrg-\(UUID().uuidString).sqlite"))
        try p.createTable(TableDef(name: "S", fields: [FieldDef(name: "ID", type: .autoNumber, isPrimaryKey: true), FieldDef(name: "Region", type: .shortText), FieldDef(name: "Item", type: .shortText), FieldDef(name: "Amt", type: .currency), FieldDef(name: "On", type: .dateTime)]))
        try p.db.execute("INSERT INTO S(Region,Item,Amt,\"On\") VALUES ('N','a',10,'2024-01-05'),('N','b',20,'2024-02-10'),('S','c',5,'2024-01-20'),('S','d',15,'2024-03-01'),('S','e',30,'2024-03-15')")
        var r = ReportDef.generate(for: try p.loadTable("S")); r.groupBy = "Region"; r.sortBy = "ID"; r.grandTotals = true
        let ai = try XCTUnwrap(r.columns.firstIndex { $0.field == "Amt" }); r.columns[ai].aggregate = "sum"
        let lines = try ReportEngine.layout(project: p, report: r)
        let kinds = lines.map { $0.kind }
        XCTAssertEqual(kinds.filter { $0 == .groupHeader }.count, 2); XCTAssertEqual(kinds.filter { $0 == .groupFooter }.count, 2); XCTAssertEqual(kinds.filter { $0 == .grandTotal }.count, 1)
        let foot = lines.filter { $0.kind == .groupFooter }.map { $0.cells[ai] }; XCTAssertEqual(foot.count, 2)
        XCTAssertTrue(foot[0].contains("30")); XCTAssertTrue(foot[1].contains("50"))
        XCTAssertTrue(try XCTUnwrap(lines.last { $0.kind == .grandTotal }).cells[ai].contains("80"))
        r.groupBy = "On"; r.groupInterval = "month"
        let months = try ReportEngine.layout(project: p, report: r).filter { $0.kind == .groupHeader }.count; XCTAssertEqual(months, 3)
        r.hideDetails = true; XCTAssertTrue(try ReportEngine.layout(project: p, report: r).filter { $0.kind == .detail }.isEmpty)
        let u = FileManager.default.temporaryDirectory.appendingPathComponent("rg-\(UUID().uuidString).pdf"); try ReportEngine.renderPDF(project: p, report: r, to: u)
        XCTAssertGreaterThan(PDFDocument(url: u)?.pageCount ?? 0, 0)
    }

    func testQueryDesignerTypesBattery() throws {
        let p = try Project(url: FileManager.default.temporaryDirectory.appendingPathComponent("accqd-\(UUID().uuidString).sqlite"))
        try p.createTable(TableDef(name: "S", fields: [FieldDef(name: "ID", type: .autoNumber, isPrimaryKey: true), FieldDef(name: "Region", type: .shortText), FieldDef(name: "Qtr", type: .shortText), FieldDef(name: "Amt", type: .integer)]))
        try p.db.execute("INSERT INTO S(Region,Qtr,Amt) VALUES ('N','Q1',10),('N','Q2',20),('S','Q1',5),('S','Q1',7),('S','Q2',30)")
        let r = QueryRunner(project: p)
        // totals query with criteria + sort
        var q = QueryDef(); q.tables = ["S"]; q.useGrouping = true
        q.fields = [QueryField(table: "S", field: "Region", sort: "ASC"), { var f = QueryField(table: "S", field: "Amt", alias: "Total"); f.aggregate = .sum; return f }()]
        XCTAssertEqual(try r.run(q).rows.map { $0.map(\.description).joined(separator: ",") }, ["N,30", "S,42"])
        // parameter query
        var pq = QueryDef(); pq.tables = ["S"]; pq.fields = [QueryField(table: "S", field: "Amt", sort: "ASC", criteria: "> [Min amount]")]
        XCTAssertEqual(try r.run(pq, parameters: ["Min amount": "9"]).rows.map { $0[0].description }, ["10", "20", "30"])
        // crosstab through SQL
        let ct = try r.execute(sql: "TRANSFORM Sum(Amt) AS T SELECT Region FROM S GROUP BY Region PIVOT Qtr")
        XCTAssertEqual(ct.columns, ["Region", "Q1", "Q2"]); XCTAssertEqual(ct.rows.map { $0.map(\.description).joined(separator: ",") }, ["N,10,20", "S,12,30"])
        // make-table, append, update, delete designer queries
        var mk = QueryDef(); mk.type = .makeTable; mk.targetTable = "Big"; mk.tables = ["S"]; mk.fields = [QueryField(table: "S", field: "Region"), QueryField(table: "S", field: "Amt", criteria: ">= 20")]
        _ = try r.run(mk); XCTAssertEqual(try p.db.scalar("SELECT COUNT(*) FROM Big").description, "2")
        var up = QueryDef(); up.type = .update; up.tables = ["S"]; var uf = QueryField(table: "S", field: "Amt", criteria: "< 10"); uf.updateTo = "Amt * 10"; up.fields = [uf]
        _ = try r.run(up); XCTAssertEqual(try p.db.scalar("SELECT Sum(Amt) FROM S").description, "180")
        var del = QueryDef(); del.type = .delete; del.tables = ["S"]; del.fields = [QueryField(table: "S", field: "Region", criteria: "= 'N'")]
        _ = try r.run(del); XCTAssertEqual(try p.db.scalar("SELECT COUNT(*) FROM S").description, "3")
    }

    func testDatabaseTemplatesCreateObjects() throws {
        for t in DatabaseTemplates.all {
            let p = try Project(url: FileManager.default.temporaryDirectory.appendingPathComponent("acctpl-\(UUID().uuidString).sqlite"))
            let main = try DatabaseTemplates.create(t, in: p)
            XCTAssertEqual(Set(try p.tableNames()), Set(t.tables.map(\.name))); XCTAssertTrue(try p.tableNames().contains(main))
            XCTAssertEqual(try p.objects(.form).count, t.tables.count); XCTAssertEqual(try p.objects(.report).count, t.tables.count)
            let td = try TableData(project: p, table: main); XCTAssertNoThrow(try td.insert([:]))
        }
        XCTAssertEqual(DatabaseTemplates.all.map(\.name), ["Contacts", "Asset tracking", "Students", "Event management"])
    }
}
