import SwiftUI
import AccessKit

struct RelationshipsView: View {
    @EnvironmentObject var app: AppState
    let controller: DocController
    @State private var visible: [String] = []
    @State private var pos: [String: CGPoint] = [:]
    @State private var rels: [Relationship] = []
    @State private var defs: [String: TableDef] = [:]
    @State private var edit: RelEdit?
    @State private var loaded = false
    @State private var dragStart: [String: CGPoint] = [:]
    @State private var selTable: String?

    struct RelEdit: Identifiable { let id = UUID(); var rel: Relationship; var isNew: Bool }
    let boxW: CGFloat = 150, headH: CGFloat = 22, rowH: CGFloat = 18

    func boxHeight(_ t: String) -> CGFloat { headH + CGFloat(defs[t]?.fields.count ?? 0) * rowH + 4 }
    func fieldY(_ t: String, _ f: String) -> CGFloat { let i = defs[t]?.fields.firstIndex { $0.name == f } ?? 0; return (pos[t]?.y ?? 0) + headH + CGFloat(i) * rowH + rowH / 2 }

    var body: some View {
        ScrollView([.horizontal, .vertical]) {
            ZStack(alignment: .topLeading) {
                Theme.designCanvas.frame(width: 2400, height: 1600)
                Canvas { ctx, _ in
                    for r in rels {
                        guard let pp = pos[r.parentTable], let cp = pos[r.childTable] else { continue }
                        let py = fieldY(r.parentTable, r.parentField), cy = fieldY(r.childTable, r.childField)
                        let parentRight = pp.x + boxW <= cp.x
                        let px = parentRight ? pp.x + boxW : pp.x, cx = parentRight ? cp.x : (cp.x >= pp.x ? cp.x : cp.x + boxW)
                        let dir: CGFloat = parentRight ? 1 : -1
                        var path = Path(); path.move(to: CGPoint(x: px, y: py))
                        let mid = (px + cx) / 2
                        if r.parentTable == r.childTable { path.addLine(to: CGPoint(x: px + 25, y: py)); path.addLine(to: CGPoint(x: px + 25, y: cy)); path.addLine(to: CGPoint(x: px, y: cy)) }
                        else { _ = mid; path.addLine(to: CGPoint(x: px + 8 * dir, y: py)); path.addLine(to: CGPoint(x: cx - 8 * dir, y: cy)); path.addLine(to: CGPoint(x: cx, y: cy)) }   // short stubs, straight run between them, as in Access
                        ctx.stroke(path, with: .color(Color(white: 0.25)), lineWidth: 1)
                        ctx.draw(Text("1").font(.system(size: 9)), at: CGPoint(x: px + 8 * dir, y: py - 8))
                        ctx.draw(Text(r.kind == .oneToOne ? "1" : "∞").font(.system(size: 10)), at: CGPoint(x: cx - 8 * dir, y: cy - 8))
                    }
                }.frame(width: 2400, height: 1600).allowsHitTesting(false)
                // clickable midpoint handles
                ForEach(rels) { r in
                    if let pp = pos[r.parentTable], let cp = pos[r.childTable] {
                        let mx = (pp.x + cp.x + boxW) / 2, my = (fieldY(r.parentTable, r.parentField) + fieldY(r.childTable, r.childField)) / 2
                        Color.clear.frame(width: 18, height: 18).contentShape(Rectangle())
                            .offset(x: (r.parentTable == r.childTable ? pp.x + boxW + 25 : mx) - 9, y: my - 9)
                            .onTapGesture(count: 2) { edit = RelEdit(rel: r, isNew: false) }.help("Double-click to edit relationship \(r.name)")
                    }
                }
                ForEach(visible, id: \.self) { t in box(t) }
                if visible.isEmpty { Text("Use “Add Tables” to place tables on the canvas, then drag a field from one table onto a field of another to create a relationship.").foregroundColor(.secondary).padding(30) }
            }
        }
        .defaultScrollAnchor(.topLeading)
        .background(Theme.designCanvas)
        .onAppear { load(); wire() }
        .sheet(item: $edit) { e in RelEditor(edit: e, onDone: { refresh() }).environmentObject(app) }
    }

    func box(_ t: String) -> some View {
        let d = defs[t]; let selected = selTable == t
        return VStack(spacing: 0) {
            Text(t).font(.system(size: 11)).foregroundColor(Theme.text).padding(.leading, 8).frame(maxWidth: .infinity, alignment: .leading).frame(height: headH).background(Color.white)
                .contentShape(Rectangle()).onTapGesture { selTable = t }
                .gesture(DragGesture().onChanged { v in
                    selTable = t
                    let base = dragStart[t] ?? pos[t] ?? .zero; dragStart[t] = base
                    pos[t] = CGPoint(x: max(0, base.x + v.translation.width), y: max(0, base.y + v.translation.height))
                }.onEnded { _ in dragStart[t] = nil; saveLayout() })
                .accessContextMenu { [MenuEntry(title: "Hide Table", icon: "eye.slash", action: { visible.removeAll { $0 == t }; saveLayout() })] }
            Rectangle().fill(Theme.accent.opacity(0.5)).frame(height: 1)
            VStack(spacing: 0) {
                ForEach(d?.fields ?? []) { f in
                    HStack(spacing: 4) { if f.isPrimaryKey { AccessIcon(name: "key.fill", size: 11).foregroundColor(Color(white: 0.25)).frame(width: 14) } else { Color.clear.frame(width: 14, height: 1) }
                        Text(f.name).font(.system(size: 10)).foregroundColor(Theme.text); Spacer() }
                        .padding(.horizontal, 6).frame(height: rowH).background(selected && f.isPrimaryKey ? Theme.fieldSelected : Color.clear).contentShape(Rectangle())
                        .onDrag { NSItemProvider(object: "\(t)|\(f.name)" as NSString) }
                        .onDrop(of: [.plainText], isTargeted: nil) { prov in
                            _ = prov.first?.loadObject(ofClass: NSString.self) { s, _ in
                                guard let str = s as? String else { return }; let p = str.components(separatedBy: "|"); guard p.count == 2 else { return }
                                DispatchQueue.main.async { newRel(from: (p[0], p[1]), to: (t, f.name)) } }
                            return true }
                }
            }.padding(.bottom, 4)
        }.frame(width: boxW).background(Color.white).overlay(Rectangle().stroke(selected ? Theme.tableSelected : Theme.accent, lineWidth: selected ? 3 : 1.5)).offset(x: pos[t]?.x ?? 0, y: pos[t]?.y ?? 0)
    }

    func newRel(from a: (String, String), to b: (String, String)) {
        // The side that is a primary key / unique is the parent ("one") side.
        let fa = defs[a.0]?.fields.first { $0.name == a.1 }, fb = defs[b.0]?.fields.first { $0.name == b.1 }
        let aParent = (fa?.isPrimaryKey ?? false) || (fa?.unique ?? false), bParent = (fb?.isPrimaryKey ?? false) || (fb?.unique ?? false)
        let (p, c) = aParent || !bParent ? (a, b) : (b, a)
        edit = RelEdit(rel: Relationship(parentTable: p.0, parentField: p.1, childTable: c.0, childField: c.1), isNew: true)
    }

    func load() {
        guard !loaded, let p = app.project else { return }; loaded = true
        refresh()
        if let j = try? p.db.scalar("SELECT json FROM _mx_layout WHERE key='relationships'").description, let d = j.data(using: .utf8),
           let l = try? JSONDecoder().decode(Layout.self, from: d) { visible = l.visible.filter { defs[$0] != nil }; pos = l.pos.mapValues { CGPoint(x: $0[0], y: $0[1]) } }
        else { visible = Set(rels.flatMap { [$0.parentTable, $0.childTable] }).sorted(); if visible.isEmpty { visible = Array(defs.keys.sorted().prefix(6)) }; autoLayout(visible) }
    }
    struct Layout: Codable { var visible: [String]; var pos: [String: [Double]] }
    /// Columns by dependency depth (parents left, children right) so relationship lines don't cross boxes.
    func autoLayout(_ ts: [String]) {
        func depth(_ t: String, _ seen: Set<String> = []) -> Int {
            let parents = rels.filter { $0.childTable == t && $0.parentTable != t && !seen.contains($0.parentTable) }.map(\.parentTable)
            return parents.isEmpty ? 0 : 1 + (parents.map { depth($0, seen.union([t])) }.max() ?? 0)
        }
        var rowInCol: [Int: Int] = [:]
        for t in ts where pos[t] == nil {
            let d = depth(t); let r = rowInCol[d, default: 0]; rowInCol[d] = r + 1
            pos[t] = CGPoint(x: 40 + CGFloat(d) * 280, y: 40 + CGFloat(r) * 230)
        }
    }
    func saveLayout() {
        let l = Layout(visible: visible, pos: pos.mapValues { [Double($0.x), Double($0.y)] })
        if let d = try? JSONEncoder().encode(l), let s = String(data: d, encoding: .utf8) { try? app.project?.db.execute("INSERT INTO _mx_layout(key,json) VALUES('relationships',?) ON CONFLICT(key) DO UPDATE SET json=excluded.json", [.text(s)]) }
    }
    func refresh() {
        guard let p = app.project else { return }
        rels = (try? p.relationships()) ?? []
        defs = Dictionary(uniqueKeysWithValues: ((try? p.tableNames()) ?? []).compactMap { t in (try? p.loadTable(t)).map { (t, $0) } })
        visible = visible.filter { defs[$0] != nil }
    }

    func wire() {
        controller.save = { saveLayout(); app.statusText = "Relationship layout saved." }
        controller.perform = { cmd in
            DispatchQueue.main.async {
                switch cmd {
                case "rel.add":
                    let rest = defs.keys.filter { !visible.contains($0) }.sorted()
                    guard !rest.isEmpty else { app.info("All tables are already shown."); return }
                    if let t = app.pickTable(rest, "Show Table") { visible.append(t); autoLayout([t]); if pos[t] == nil { pos[t] = CGPoint(x: 40, y: 40) }; saveLayout() }
                case "rel.hide": if let t = selTable { visible.removeAll { $0 == t }; selTable = nil; saveLayout() } else { app.info("Click a table first.") }
                case "rel.direct":
                    guard let t = selTable else { app.info("Click a table first, then choose Direct Relationships."); return }
                    let related = Set(rels.filter { $0.parentTable == t || $0.childTable == t }.flatMap { [$0.parentTable, $0.childTable] })
                    visible = defs.keys.sorted().filter { related.contains($0) || $0 == t }; autoLayout(visible); saveLayout()
                case "rel.all": visible = defs.keys.sorted(); pos = [:]; autoLayout(visible); saveLayout()
                case "rel.clear": visible = []; saveLayout()
                case "rel.close": if let id = app.activeTab { app.close(id) }
                case "rel.edit":
                    if rels.isEmpty { app.info("There are no relationships yet. Drag a field from one table onto a field of another table to create one.") }
                    else if rels.count == 1 { edit = RelEdit(rel: rels[0], isNew: false) }
                    else if let name = app.pickTable(rels.map(\.name), "Choose the relationship to edit"), let r = rels.first(where: { $0.name == name }) { edit = RelEdit(rel: r, isNew: false) }
                case "rel.junction": junction()
                default: break
                }
            }
        }
    }

    /// Many-to-many via a junction table with a composite primary key and two enforced relationships.
    func junction() {
        let ts = defs.keys.sorted(); guard ts.count >= 2 else { app.info("You need at least two tables."); return }
        guard let a = app.pickTable(ts, "Many-to-many: first table"), let b = app.pickTable(ts.filter { $0 != a }, "Many-to-many: second table (with \(a))") else { return }
        guard let name = promptText("Junction table name", initial: "\(a)_\(b)"), !name.isEmpty else { return }
        guard let pa = defs[a]?.primaryKeys.first, let pb = defs[b]?.primaryKeys.first else { app.info("Both tables need a primary key."); return }
        func fkType(_ t: FieldType) -> FieldType { t == .autoNumber ? .integer : t }
        let fa = "\(a)ID", fb = "\(b)ID"
        do {
            try app.project?.createTable(TableDef(name: name, fields: [FieldDef(name: fa, type: fkType(pa.type), isPrimaryKey: true, required: true), FieldDef(name: fb, type: fkType(pb.type), isPrimaryKey: true, required: true)]))
            try app.project?.addRelationship(Relationship(parentTable: a, parentField: pa.name, childTable: name, childField: fa, cascadeDelete: true))
            try app.project?.addRelationship(Relationship(parentTable: b, parentField: pb.name, childTable: name, childField: fb, cascadeDelete: true))
            app.navVersion += 1; refresh(); visible.append(name); autoLayout([name]); saveLayout()
        } catch { app.showError(error) }
    }
}

struct RelEditor: View {
    @EnvironmentObject var app: AppState
    @Environment(\.dismiss) var dismiss
    @State var edit: RelationshipsView.RelEdit
    var onDone: () -> Void
    init(edit: RelationshipsView.RelEdit, onDone: @escaping () -> Void) { _edit = State(initialValue: edit); self.onDone = onDone }
    func flatButton(_ t: String, primary: Bool = false, enabled: Bool = true, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Text(t).font(.system(size: 12)).foregroundColor(enabled ? Theme.text : Theme.textDisabled).frame(width: 92, height: 26)
            .background(Color(white: 0.98)).overlay(Rectangle().stroke(primary ? Color.black.opacity(0.75) : Color(white: 0.72), lineWidth: primary ? 1.5 : 1)) }.buttonStyle(.plain).disabled(!enabled)
    }
    func combo(_ text: String) -> some View {
        HStack { Text(text).font(.system(size: 12)).foregroundColor(Theme.text).lineLimit(1); Spacer(); AccessIcon(name: "chevron.down", size: 11, color: Theme.groupLabel) }
            .padding(.horizontal, 5).frame(width: 150, height: 22).background(Color.white).overlay(Rectangle().stroke(Color(white: 0.72), lineWidth: 1))
    }
    func check(_ title: String, _ on: Binding<Bool>, enabled: Bool = true) -> some View {
        HStack(spacing: 6) { Image(systemName: on.wrappedValue ? "checkmark.square" : "square").font(.system(size: 13)); Text(title).font(.system(size: 12)) }
            .foregroundColor(enabled ? Theme.text : Theme.textDisabled).contentShape(Rectangle()).onTapGesture { if enabled { on.wrappedValue.toggle() } }
    }
    func apply() {
        do {
            if !edit.isNew { try app.project?.deleteRelationship(id: edit.rel.id) }
            var r = edit.rel; r.name = "\(r.parentTable)_\(r.childTable)_\(r.childField)"
            try app.project?.addRelationship(r); onDone(); dismiss()
        } catch { app.showError(error, title: "Relationship error") }
    }
    var body: some View {
        VStack(spacing: 0) {
            HStack { Text("Edit Relationships").font(.system(size: 12)).foregroundColor(Theme.text); Spacer(); AccessIcon(name: "xmark", size: 14).onTapGesture { dismiss() } }
                .padding(.horizontal, 10).frame(height: 30).background(Color(hex: 0xEBF1DD))
            HStack(alignment: .top, spacing: 14) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .bottom, spacing: 8) {
                        VStack(alignment: .leading, spacing: 3) { Text("Table/Query:").font(.system(size: 12)); combo(edit.rel.parentTable) }
                        VStack(alignment: .leading, spacing: 3) { Text("Related Table/Query:").font(.system(size: 12)).fixedSize(); combo(edit.rel.childTable) }
                    }
                    HStack(spacing: 0) { Text(edit.rel.parentField).font(.system(size: 12)).padding(.horizontal, 5).frame(width: 154, height: 24, alignment: .leading).overlay(Rectangle().stroke(Color(white: 0.72), lineWidth: 0.5))
                        Text(edit.rel.childField).font(.system(size: 12)).padding(.horizontal, 5).frame(width: 154, height: 24, alignment: .leading).overlay(Rectangle().stroke(Color(white: 0.72), lineWidth: 0.5)) }.background(Color.white)
                    VStack(alignment: .leading, spacing: 7) {
                        check("Enforce Referential Integrity", $edit.rel.enforceIntegrity)
                        check("Cascade Update Related Fields", $edit.rel.cascadeUpdate, enabled: edit.rel.enforceIntegrity).padding(.leading, 12)
                        check("Cascade Delete Related Records", $edit.rel.cascadeDelete, enabled: edit.rel.enforceIntegrity).padding(.leading, 12)
                    }.padding(10).frame(width: 316, alignment: .leading).overlay(Rectangle().stroke(Color(white: 0.8), lineWidth: 1))
                    HStack(spacing: 10) { Text("Relationship Type:").font(.system(size: 12, weight: .semibold)).fixedSize()
                        AccessPicker(selection: $edit.rel.kind, options: [("One-To-Many", RelationshipKind.oneToMany), ("One-To-One", RelationshipKind.oneToOne)], width: 150) }
                }
                VStack(spacing: 8) {
                    flatButton(edit.isNew ? "Create" : "OK", primary: true) { apply() }
                    flatButton("Cancel") { dismiss() }
                    if !edit.isNew { flatButton("Delete") { do { try app.project?.deleteRelationship(id: edit.rel.id); onDone(); dismiss() } catch { app.showError(error) } } }
                }.padding(.top, 20)
            }.padding(12)
        }.frame(width: 520).background(Color(hex: 0xF0F0F0))
    }
}
