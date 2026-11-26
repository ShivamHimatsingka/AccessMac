import Foundation

/// Creates a realistic multi-table sample project (customers, products, orders, order lines) with forms, a query, a report and a macro.
public enum SampleDatabase {
    /// Creates the sample as a real Access database file and returns the open document.
    public static func createDocument(at url: URL, customers: Int = 60, orders: Int = 400) throws -> AccessDocument {
        let doc = try AccessDocument.create(at: url)
        try populate(doc.project, customers: customers, orders: orders)
        try doc.save()
        return doc
    }

    /// Fills an (empty) project with the sample tables, data, queries, forms, report, macro and script.
    public static func populate(_ p: Project, customers: Int = 60, orders: Int = 400) throws {
        try p.createTable(TableDef(name: "Customers", fields: [
            FieldDef(name: "CustomerID", type: .autoNumber, isPrimaryKey: true),
            FieldDef(name: "Company", type: .shortText, description: "Company name", required: true),
            FieldDef(name: "Contact", type: .shortText), FieldDef(name: "Email", type: .hyperlink),
            FieldDef(name: "Country", type: .shortText, indexed: true, defaultValue: "'USA'"),
            FieldDef(name: "Active", type: .boolean, defaultValue: "1"),
            FieldDef(name: "Notes", type: .longText)]))
        try p.createTable(TableDef(name: "Products", fields: [
            FieldDef(name: "ProductID", type: .autoNumber, isPrimaryKey: true),
            FieldDef(name: "ProductName", type: .shortText, required: true, unique: true),
            FieldDef(name: "Category", type: .shortText, indexed: true),
            FieldDef(name: "UnitPrice", type: .currency, validationRule: "UnitPrice >= 0", validationText: "Unit price can't be negative.")]))
        try p.createTable(TableDef(name: "Orders", fields: [
            FieldDef(name: "OrderID", type: .autoNumber, isPrimaryKey: true),
            FieldDef(name: "CustomerID", type: .integer, required: true, indexed: true),
            FieldDef(name: "OrderDate", type: .dateTime, format: "Short Date"),
            FieldDef(name: "Shipped", type: .boolean)]))
        try p.createTable(TableDef(name: "OrderDetails", fields: [
            FieldDef(name: "DetailID", type: .autoNumber, isPrimaryKey: true),
            FieldDef(name: "OrderID", type: .integer, required: true, indexed: true),
            FieldDef(name: "ProductID", type: .integer, required: true, indexed: true),
            FieldDef(name: "Quantity", type: .integer, defaultValue: "1", validationRule: "Quantity > 0", validationText: "Quantity must be greater than zero."),
            FieldDef(name: "LineTotal", type: .calculated, calculation: "Quantity * 1.0")]))
        try p.addRelationship(Relationship(parentTable: "Customers", parentField: "CustomerID", childTable: "Orders", childField: "CustomerID", cascadeUpdate: true))
        try p.addRelationship(Relationship(parentTable: "Orders", parentField: "OrderID", childTable: "OrderDetails", childField: "OrderID", cascadeUpdate: true, cascadeDelete: true))
        try p.addRelationship(Relationship(parentTable: "Products", parentField: "ProductID", childTable: "OrderDetails", childField: "ProductID"))
        let countries = ["USA", "UK", "Germany", "France", "Canada", "Japan", "Brazil"]
        let cats = ["Beverages", "Condiments", "Dairy", "Produce", "Seafood", "Bakery"]
        try p.db.transaction {
            for i in 1...customers {
                try p.db.execute("INSERT INTO Customers(Company,Contact,Email,Country,Active) VALUES(?,?,?,?,?)", [.text("Company \(i) Ltd"), .text("Contact \(i)"), .text("contact\(i)@example.com"), .text(countries[i % countries.count]), .int(i % 9 == 0 ? 0 : 1)])
            }
            for i in 1...24 { try p.db.execute("INSERT INTO Products(ProductName,Category,UnitPrice) VALUES(?,?,?)", [.text("Product \(i)"), .text(cats[i % cats.count]), .real(Double(5 + (i * 7) % 60) + 0.99)]) }
            for i in 1...orders {
                try p.db.execute("INSERT INTO Orders(CustomerID,OrderDate,Shipped) VALUES(?,?,?)", [.int(Int64(i % customers + 1)), .text("2025-\(String(format: "%02d", i % 12 + 1))-\(String(format: "%02d", i % 27 + 1))"), .int(i % 4 == 0 ? 0 : 1)])
                for k in 0..<(1 + i % 3) { try p.db.execute("INSERT INTO OrderDetails(OrderID,ProductID,Quantity) VALUES(?,?,?)", [.int(Int64(i)), .int(Int64((i + k * 5) % 24 + 1)), .int(Int64(1 + (i + k) % 9))]) }
            }
        }
        // saved query: revenue by country
        var q = QueryDef(); q.tables = ["Customers", "Orders", "OrderDetails", "Products"]
        q.joins = [QueryJoin(leftTable: "Customers", leftField: "CustomerID", rightTable: "Orders", rightField: "CustomerID"),
                   QueryJoin(leftTable: "Orders", leftField: "OrderID", rightTable: "OrderDetails", rightField: "OrderID"),
                   QueryJoin(leftTable: "Products", leftField: "ProductID", rightTable: "OrderDetails", rightField: "ProductID")]
        q.useGrouping = true
        q.fields = [QueryField(table: "Customers", field: "Country", sort: "ASC"), QueryField(table: "OrderDetails", field: "DetailID", alias: "Lines", aggregate: .count), QueryField(table: "", field: "SUM(OrderDetails.Quantity * Products.UnitPrice)", alias: "Revenue", aggregate: .expression)]
        let qj = String(data: try JSONEncoder().encode(q), encoding: .utf8)!
        try p.saveObject(.query, name: "Revenue by Country", definition: qj)
        var pq = QueryDef(); pq.tables = ["Customers"]; pq.fields = [QueryField(table: "Customers", field: "Company"), QueryField(table: "Customers", field: "Country", criteria: "[Enter country]")]
        try p.saveObject(.query, name: "Customers by Country (parameter)", definition: String(data: try JSONEncoder().encode(pq), encoding: .utf8)!)
        // forms (+ parent/child subform)
        var sub = FormDef.generate(for: try p.loadTable("Orders")); sub.title = "Orders Subform"; sub.defaultView = "Datasheet"
        try p.saveObject(.form, name: "Orders Subform", definition: sub.json())
        var f = FormDef.generate(for: try p.loadTable("Customers")); f.title = "Customer Details"
        var sf = ControlDef(type: .subform, name: "subOrders", x: 20, y: f.height - 40, w: 560, h: 170); sf.subformName = "Orders Subform"; sf.linkChild = "CustomerID"; sf.linkMaster = "CustomerID"
        f.controls.append(sf); f.height += 200; f.width = 640
        var nav = ControlDef(type: .navigation, name: "nav", x: 420, y: 20, w: 190, h: 30); nav.caption = ""; f.controls.append(nav)
        try p.saveObject(.form, name: "Customer Details", definition: f.json())
        var rep = ReportDef.generate(for: try p.loadTable("Products")); rep.title = "Products by Category"; rep.groupBy = "Category"; rep.sortBy = "ProductName"
        if let i = rep.columns.firstIndex(where: { $0.field == "UnitPrice" }) { rep.columns[i].aggregate = "avg"; rep.columns[i].format = "currency" }
        rep.conditional = [ConditionalFormat(field: "UnitPrice", op: ">", value: "50", color: "#C00000")]
        try p.saveObject(.report, name: "Products by Category", definition: rep.json())
        let m = MacroDef(steps: [MacroStep(.ifBlock, ["condition": "(SELECT COUNT(*) FROM Customers) > 10"], children: [MacroStep(.messageBox, ["message": "The database has many customers.", "title": "Check"])], else: [MacroStep(.messageBox, ["message": "Few customers."])]),
                                 MacroStep(.openForm, ["form": "Customer Details"])])
        try p.saveObject(.macro, name: "Open Customers", definition: m.json())
        try p.saveObject(.module, name: "Count Rows", definition: "// @permissions read\nfor (const t of db.tables()) {\n  const n = db.query('SELECT COUNT(*) AS n FROM \"' + t + '\"')[0].n;\n  console.log(t + ': ' + n + ' rows');\n}\n")
    }
}
