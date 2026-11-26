import SwiftUI
import AccessKit

struct NavPane: View {
    @EnvironmentObject var app: AppState
    @State private var collapsed: Set<String> = []
    @State private var selected: String?

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text("All Access Objects").font(.system(size: 17)).foregroundColor(Theme.text).lineLimit(1)
                Spacer()
                AccessMenuButton(entries: { [.header("Navigate To Category"), MenuEntry(title: "Object Type", checked: app.navGroup == "Object Type", action: { app.navGroup = "Object Type" }), .divider,
                                             .header("Sort By"), MenuEntry(title: "Name", checked: !app.navSortByDate, action: { app.navSortByDate = false }), MenuEntry(title: "Modified Date", checked: app.navSortByDate, action: { app.navSortByDate = true })] }) {
                    Image(systemName: "chevron.down.circle").font(.system(size: 14, weight: .light)).foregroundColor(Theme.groupLabel)
                }
                Image(systemName: "chevron.left.2").font(.system(size: 11)).foregroundColor(Theme.groupLabel).onTapGesture { app.navCollapsed = true }.help("Shutter Bar Open/Close")
            }.padding(.horizontal, 10).frame(height: 40)
            HStack(spacing: 4) {
                Image(systemName: "magnifyingglass").font(.system(size: 11)).foregroundColor(Theme.groupLabel)
                TextField("Search...", text: $app.navFilter).textFieldStyle(.plain).font(.system(size: 12))
                if !app.navFilter.isEmpty { Image(systemName: "xmark.circle.fill").font(.system(size: 11)).foregroundColor(Theme.groupLabel).onTapGesture { app.navFilter = "" } }
            }.padding(.horizontal, 7).frame(height: 24).background(Color.white).overlay(Rectangle().stroke(Color(white: 0.75), lineWidth: 1)).padding(.horizontal, 8).padding(.bottom, 8)

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(ObjectKind.allCases, id: \.self) { kind in categorySection(kind) }
                }
            }
        }
        .frame(maxHeight: .infinity, alignment: .top).background(Theme.navBg)
    }

    func objects(_ kind: ObjectKind) -> [DBObject] {
        _ = app.navVersion
        var o = (try? app.project?.objects(kind)) ?? []
        if !app.navFilter.isEmpty { o = o.filter { $0.name.localizedCaseInsensitiveContains(app.navFilter) } }
        if app.navSortByDate { o.sort { $0.modified > $1.modified } }
        return o
    }

    @ViewBuilder func categorySection(_ kind: ObjectKind) -> some View {
        let objs = objects(kind)
        let isCollapsed = collapsed.contains(kind.rawValue)
        HStack(spacing: 4) {
            Image(systemName: isCollapsed ? "chevron.right" : "chevron.down").font(.system(size: 8, weight: .bold)).frame(width: 10)
            Image(systemName: objectIcon(kind).0).font(.system(size: 11)).foregroundColor(objectIcon(kind).1)
            Text(kind.rawValue).font(.system(size: 12, weight: .semibold))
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
                    Image(systemName: collapsed.contains(key) ? "folder" : "folder.fill").font(.system(size: 11)).foregroundColor(.orange)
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
            Image(systemName: objectIcon(o.kind).0).font(.system(size: 11)).foregroundColor(objectIcon(o.kind).1).frame(width: 16)
            Text(o.name).font(.system(size: 12)).lineLimit(1)
            Spacer()
        }
        .padding(.leading, indent).padding(.trailing, 6).frame(height: 21)
        .background(sel ? Theme.navSelected : Color.clear).overlay(sel ? Rectangle().stroke(Color(white: 0.25), lineWidth: 1) : nil).contentShape(Rectangle())
        .onTapGesture(count: 2) { app.open(o.kind, o.name) }
        .onTapGesture { selected = "\(o.kind.rawValue)|\(o.name)" }
        .onDrag { NSItemProvider(object: "\(o.kind.rawValue)|\(o.name)" as NSString) }
        .accessContextMenu {
            var m: [MenuEntry] = [MenuEntry(title: "Open", icon: "arrow.up.right.square", bold: true, action: { app.open(o.kind, o.name) })]
            if o.kind == .table || o.kind == .form { m.append(MenuEntry(title: "Design View", icon: "ruler", action: { app.open(o.kind, o.name, design: true) })) }
            if o.kind == .table { m.append(MenuEntry(title: "Create Form from Table", icon: "rectangle.and.pencil.and.ellipsis", action: { app.createFormForTable(o.name) })); m.append(MenuEntry(title: "Create Report from Table", icon: "doc.text.below.ecg", action: { app.createReportForTable(o.name) })) }
            m.append(.divider)
            m.append(MenuEntry(title: "Rename", icon: "pencil", action: { if let n = promptText("Rename \(o.kind.singular)", "New name for '\(o.name)':", initial: o.name) { app.rename(o.kind, o.name, n) } }))
            m.append(MenuEntry(title: "Duplicate", icon: "plus.square.on.square", action: { app.duplicate(o.kind, o.name) }))
            m.append(MenuEntry(title: "Move to Folder…", icon: "folder", action: { if let f = promptText("Move to folder", "Folder name (empty = none):", initial: o.folder) { try? app.project?.setFolder(o.kind, o.name, folder: f); app.navVersion += 1 } }))
            m.append(MenuEntry(title: "Delete", icon: "xmark", tint: Color(hex: 0xC0392B), action: { app.delete(o.kind, o.name) }))
            if o.kind == .table { m.append(.divider); m.append(MenuEntry(title: "Object Dependencies", icon: "link", action: { app.sheet = .dependencies(o.name) })) }
            return m
        }
    }
}
