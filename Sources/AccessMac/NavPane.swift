import SwiftUI
import AccessKit

struct NavPane: View {
    @EnvironmentObject var app: AppState
    @State private var collapsed: Set<String> = []
    @State private var selected: String?

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text(app.navGroup == "Object Type" ? "All Access Objects" : "All Tables").font(.system(size: 17)).foregroundColor(Theme.text).lineLimit(1)
                Spacer()
                AccessMenuButton(entries: { [.header("Navigate To Category"), MenuEntry(title: "Object Type", checked: app.navGroup == "Object Type", action: { app.navGroup = "Object Type" }),
                                             MenuEntry(title: "Tables and Related Views", checked: app.navGroup == "Tables and Related Views", action: { app.navGroup = "Tables and Related Views" }), .divider,
                                             .header("Sort By"), MenuEntry(title: "Name", checked: !app.navSortByDate, action: { app.navSortByDate = false }), MenuEntry(title: "Modified Date", checked: app.navSortByDate, action: { app.navSortByDate = true })] }) {
                    AccessIcon(name: "chevron.down.circle", size: 17, color: Theme.groupLabel)
                }
                AccessIcon(name: "chevron.left.2", size: 14, color: Theme.groupLabel).onTapGesture { app.navCollapsed = true }.help("Shutter Bar Open/Close")
            }.padding(.horizontal, 10).frame(height: 40)
            HStack(spacing: 4) {
                AccessIcon(name: "magnifyingglass", size: 14, color: Theme.groupLabel)
                TextField("Search...", text: $app.navFilter).textFieldStyle(.plain).font(.system(size: 12))
                if !app.navFilter.isEmpty { AccessIcon(name: "xmark.circle.fill", size: 14, color: Theme.groupLabel).onTapGesture { app.navFilter = "" } }
            }.padding(.horizontal, 7).frame(height: 24).background(Color.white).overlay(Rectangle().stroke(Color(white: 0.75), lineWidth: 1)).padding(.horizontal, 8).padding(.bottom, 8)

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if app.navGroup == "Tables and Related Views" { relatedViews }
                    else { ForEach(ObjectKind.allCases, id: \.self) { kind in categorySection(kind) } }
                }
            }
        }
        .frame(maxHeight: .infinity, alignment: .top).background(Theme.navBg)
    }

    func objects(_ kind: ObjectKind) -> [DBObject] {
        _ = app.navVersion
        var o = (try? app.project?.objects(kind)) ?? []
        if !app.showHiddenObjects, let p = app.project { o = o.filter { !p.isHidden($0.kind, $0.name) } }
        if !app.navFilter.isEmpty { o = o.filter { $0.name.localizedCaseInsensitiveContains(app.navFilter) } }
        if app.navSortByDate { o.sort { $0.modified > $1.modified } }
        return o
    }

    /// Access's "Tables and Related Views": each table, followed by the queries/forms/reports/macros that reference it.
    @ViewBuilder var relatedViews: some View {
        let tables = objects(.table)
        let others: [DBObject] = [ObjectKind.query, .form, .report, .macro, .module].flatMap { objects($0) }
        ForEach(tables, id: \.name) { t in
            let related = others.filter { $0.definition.contains("\"\(t.name)\"") || $0.definition.localizedCaseInsensitiveContains(t.name) }
            let key = "rel/\(t.name)"
            HStack(spacing: 4) {
                Image(systemName: collapsed.contains(key) ? "chevron.right" : "chevron.down").font(.system(size: 8, weight: .bold)).frame(width: 10)
                AccessIcon(name: objectIcon(.table).0, size: 15)
                Text(t.name).font(.system(size: 12, weight: .semibold)).foregroundColor(Theme.text); Spacer()
            }.padding(.horizontal, 8).frame(height: 24).background(Theme.navHeader).contentShape(Rectangle())
            .onTapGesture { if collapsed.contains(key) { collapsed.remove(key) } else { collapsed.insert(key) } }
            if !collapsed.contains(key) { row(t, indent: 22); ForEach(related, id: \.name) { row($0, indent: 22) } }
        }
    }

    @ViewBuilder func categorySection(_ kind: ObjectKind) -> some View {
        let objs = objects(kind)
        let isCollapsed = collapsed.contains(kind.rawValue)
        HStack(spacing: 4) {
            Image(systemName: isCollapsed ? "chevron.right" : "chevron.down").font(.system(size: 8, weight: .bold)).frame(width: 10)
            AccessIcon(name: objectIcon(kind).0, size: 15)
            Text(kind.rawValue).font(.system(size: 12, weight: .semibold)).foregroundColor(Theme.text)
            Spacer()
        }
        .padding(.horizontal, 8).frame(height: 24).background(Theme.navHeader).contentShape(Rectangle())
        .onTapGesture { if isCollapsed { collapsed.remove(kind.rawValue) } else { collapsed.insert(kind.rawValue) } }
        .accessContextMenu { [MenuEntry(title: "New \(kind.singular)", icon: objectIcon(kind).0, action: { app.createObject(kind) })] }
        .onDrop(of: [.plainText], isTargeted: nil) { providers in moveDrop(providers, kind: kind, folder: "") }
        if !isCollapsed {
            let folders = Array(Set(objs.map(\.folder).filter { !$0.isEmpty })).sorted()
            ForEach(folders, id: \.self) { f in
                let key = "\(kind.rawValue)/\(f)"
                HStack(spacing: 4) {
                    AccessIcon(name: "folder", size: 15)
                    Text(f).font(.system(size: 12))
                    Spacer()
                }.padding(.leading, 18).frame(height: 20).contentShape(Rectangle())
                .onTapGesture { if collapsed.contains(key) { collapsed.remove(key) } else { collapsed.insert(key) } }
                .onDrop(of: [.plainText], isTargeted: nil) { providers in moveDrop(providers, kind: kind, folder: f) }
                .accessContextMenu { [MenuEntry(title: "Rename Folder…", action: { if let n = promptText("Rename folder", initial: f) { for o in objs where o.folder == f { try? app.project?.setFolder(kind, o.name, folder: n) }; app.navVersion += 1 } })] }
                if !collapsed.contains(key) { ForEach(objs.filter { $0.folder == f }, id: \.name) { row($0, indent: 34) } }
            }
            ForEach(objs.filter { $0.folder.isEmpty }, id: \.name) { row($0, indent: 22) }
        }
    }

    func moveDrop(_ providers: [NSItemProvider], kind: ObjectKind, folder: String) -> Bool {
        guard let p = providers.first else { return false }
        _ = p.loadObject(ofClass: NSString.self) { s, _ in
            guard let str = s as? String else { return }
            let parts = str.components(separatedBy: "|"); guard parts.count == 2, parts[0] == kind.rawValue else { return }
            DispatchQueue.main.async { try? app.project?.setFolder(kind, parts[1], folder: folder); app.navVersion += 1 }
        }
        return true
    }

    func row(_ o: DBObject, indent: CGFloat) -> some View {
        let sel = selected == "\(o.kind.rawValue)|\(o.name)"
        return HStack(spacing: 5) {
            AccessIcon(name: objectIcon(o.kind).0, size: 15).frame(width: 16)
            Text(o.name).font(.system(size: 12)).foregroundColor(Theme.text).lineLimit(1)
            Spacer()
            if o.kind == .table, let p = app.project, LinkedTables.info(p, o.name) != nil { AccessIcon(name: "link", size: 11).help("Linked table (read-only)") }
        }
        .padding(.leading, indent).padding(.trailing, 6).frame(height: 21)
        .background(sel ? Theme.navSelected : Color.clear).overlay(sel ? Rectangle().stroke(Color(white: 0.25), lineWidth: 1) : nil).contentShape(Rectangle())
        .onTapGesture(count: 2) { app.open(o.kind, o.name) }
        .onTapGesture { selected = "\(o.kind.rawValue)|\(o.name)" }
        .onDrag { NSItemProvider(object: "\(o.kind.rawValue)|\(o.name)" as NSString) }
        .accessContextMenu {
            let isTable = o.kind == .table; let linked = isTable && (app.project.map { LinkedTables.info($0, o.name) != nil } ?? false)
            var m: [MenuEntry] = [MenuEntry(title: "Open", icon: "arrow.up.right.square", bold: true, action: { app.open(o.kind, o.name) })]
            if o.kind == .table || o.kind == .form || o.kind == .report || o.kind == .query { m.append(MenuEntry(title: o.kind == .report ? "Design View" : "Design View", icon: "ruler", action: { app.open(o.kind, o.name, design: true) })) }
            if isTable {
                var imp = MenuEntry(title: "Import", icon: nil, action: {}); imp.submenu = [MenuEntry(title: "Text File", icon: "doc.plaintext", action: { app.command("import.csv") }), MenuEntry(title: "Excel Spreadsheet", icon: "tablecells", action: { app.command("import.xlsx") }), MenuEntry(title: "XML File", icon: "chevron.left.forwardslash.chevron.right", action: { app.command("import.xml") }), MenuEntry(title: "Access", icon: "externaldrive", action: { app.command("import.access") })]
                var exp = MenuEntry(title: "Export", icon: nil, action: {}); exp.submenu = ["Excel": "export.xlsx", "Text File": "export.csv", "XML File": "export.xml", "PDF or XPS": "export.pdf", "HTML Document": "export.html"].sorted { $0.key < $1.key }.map { (t, c) in MenuEntry(title: t, icon: "square.and.arrow.up", action: { app.exportFormat = c; app.sheet = .exportDialog(o.name) }) }
                m.append(imp); m.append(exp)
            }
            m.append(.divider)
            m.append(MenuEntry(title: "Rename", icon: "pencil", action: { if let n = promptText("Rename \(o.kind.singular)", "New name for '\(o.name)':", initial: o.name) { app.rename(o.kind, o.name, n) } }))
            m.append(MenuEntry(title: "Hide in this Group", action: { try? app.project?.setHidden(o.kind, o.name, true); app.navVersion += 1 }))
            m.append(MenuEntry(title: "Delete", action: { app.delete(o.kind, o.name) }))
            m.append(.divider)
            m.append(MenuEntry(title: "Cut", icon: "scissors", action: { app.navClipboard = (o.kind, o.name, true) }))
            m.append(MenuEntry(title: "Copy", icon: "doc.on.doc", action: { app.navClipboard = (o.kind, o.name, false) }))
            m.append(MenuEntry(title: "Paste", icon: "doc.on.clipboard", enabled: app.navClipboard != nil, action: { if let c = app.navClipboard { app.pasteObject(c.kind, c.name, cut: c.cut); if c.cut { app.navClipboard = nil } } }))
            if isTable {
                m.append(.divider)
                m.append(MenuEntry(title: "Linked Table Manager", icon: "link", action: { app.sheet = .linkManager }))
                m.append(MenuEntry(title: "Refresh Link", icon: "arrow.clockwise", enabled: linked, action: { if let p = app.project { do { let n = try LinkedTables.refresh(project: p, table: o.name); app.statusText = "Refreshed \(o.name): \(n) rows."; app.navVersion += 1 } catch { app.showError(error) } } }))
                m.append(MenuEntry(title: "Convert to Local Table", icon: "xmark", enabled: linked, action: { if let p = app.project { try? LinkedTables.unlink(p, o.name); app.navVersion += 1 } }))
                m.append(MenuEntry(title: "Table Properties", icon: "list.bullet.rectangle", action: { app.open(.table, o.name, design: true); DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { app.activeController?.perform?("design.props") } }))
            }
            return m
        }
    }
}
