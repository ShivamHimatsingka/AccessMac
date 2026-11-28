import Foundation

/// Starter databases offered on the Access start screen (own designs: tables, a form and a report for each).
public enum DatabaseTemplates {
    public struct Template { public let name: String; public let tables: [TableDef]; public let mainTable: String }
    static func f(_ n: String, _ t: FieldType, _ extra: (inout FieldDef) -> Void = { _ in }) -> FieldDef { var d = FieldDef(name: n, type: t); extra(&d); return d }
    static var id: FieldDef { var d = FieldDef(name: "ID", type: .autoNumber); d.isPrimaryKey = true; return d }

    public static let all: [Template] = [
        Template(name: "Contacts", tables: [TableDef(name: "Contacts", fields: [id, f("First Name", .shortText), f("Last Name", .shortText), f("Company", .shortText), f("Job Title", .shortText), f("Email", .hyperlink), f("Business Phone", .shortText), f("Mobile Phone", .shortText), f("Address", .shortText), f("City", .shortText), f("Country", .shortText), f("Birthday", .dateTime), f("Notes", .longText)])], mainTable: "Contacts"),
        Template(name: "Asset tracking", tables: [
            TableDef(name: "Assets", fields: [id, f("Asset Name", .shortText), f("Category", .shortText), f("Serial Number", .shortText), f("Purchase Date", .dateTime), f("Purchase Price", .currency), f("Location", .shortText), f("Status", .shortText) { $0.defaultValue = "'In use'" }, f("Notes", .longText)]),
            TableDef(name: "Maintenance", fields: [id, f("Asset", .integer), f("Date", .dateTime), f("Description", .shortText), f("Cost", .currency)])], mainTable: "Assets"),
        Template(name: "Students", tables: [
            TableDef(name: "Students", fields: [id, f("First Name", .shortText), f("Last Name", .shortText), f("Student Number", .shortText), f("Date of Birth", .dateTime), f("Email", .hyperlink), f("Grade", .shortText), f("Guardian", .shortText), f("Guardian Phone", .shortText), f("Notes", .longText)]),
            TableDef(name: "Courses", fields: [id, f("Course Name", .shortText), f("Teacher", .shortText), f("Room", .shortText)])], mainTable: "Students"),
        Template(name: "Event management", tables: [
            TableDef(name: "Events", fields: [id, f("Title", .shortText), f("Start", .dateTime), f("End", .dateTime), f("Location", .shortText), f("Description", .longText), f("Budget", .currency)]),
            TableDef(name: "Attendees", fields: [id, f("Event", .integer), f("Name", .shortText), f("Email", .hyperlink), f("Registered", .boolean)])], mainTable: "Events"),
    ]

    @discardableResult
    public static func create(_ t: Template, in p: Project) throws -> String {
        for d in t.tables { try p.createTable(d) }
        if t.tables.count > 1 {
            let main = t.tables[0], child = t.tables[1]
            if let fk = child.fields.first(where: { $0.type == .integer && $0.name != "ID" }) { try? p.addRelationship(Relationship(name: "\(main.name)_\(child.name)", parentTable: main.name, parentField: "ID", childTable: child.name, childField: fk.name, enforceIntegrity: false)) }
        }
        for d in t.tables {
            var form = FormDef.generate(for: d); form.title = d.name; try p.saveObject(.form, name: "\(d.name) Form", definition: form.json())
            var rep = ReportDef.generate(for: d); rep.title = d.name; try p.saveObject(.report, name: "\(d.name) Report", definition: rep.json())
        }
        return t.mainTable
    }
}
