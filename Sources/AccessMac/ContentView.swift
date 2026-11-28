import SwiftUI
import AccessKit

struct ContentView: View {
    @EnvironmentObject var app: AppState
    @State private var navWidth: CGFloat = 326

    var body: some View {
        Group { if app.project == nil { StartScreen() } else if app.showBackstage { Backstage() } else { mainBody } }
        .onChange(of: app.alert?.id) { _ in
            guard let a = app.alert else { return }
            DispatchQueue.main.async {
                let box = AccessAlert(); box.messageText = a.title; box.informativeText = a.message; box.alertStyle = a.cancel ? .warning : .informational
                box.addButton(withTitle: a.primary); if a.cancel { box.addButton(withTitle: "Cancel") }
                app.alert = nil
                if box.runModal() == .alertFirstButtonReturn { a.action?() }
            }
        }
        .sheet(item: $app.sheet) { s in SheetHost(kind: s).environmentObject(app) }
    }

    var mainBody: some View {
        VStack(spacing: 0) {
            QuickAccessBar()
            RibbonView()
            ZStack {
                HStack(spacing: 0) {
                    if app.project != nil {
                        if app.navCollapsed {
                            VStack { Image(systemName: "chevron.right.2").font(.system(size: 10)).padding(.top, 8).onTapGesture { app.navCollapsed = false }
                                Text("Navigation Pane").font(.system(size: 11)).rotationEffect(.degrees(-90)).fixedSize().frame(width: 18).padding(.top, 50); Spacer() }
                                .frame(width: 22).background(Theme.navHeader)
                        } else {
                            NavPane().frame(width: navWidth)
                            Rectangle().fill(Theme.ribbonBorder).frame(width: 4).onHover { if $0 { NSCursor.resizeLeftRight.push() } else { NSCursor.pop() } }
                                .gesture(DragGesture(minimumDistance: 1).onChanged { navWidth = min(max(navWidth + $0.translation.width, 150), 480) })
                        }
                    }
                    VStack(spacing: 0) {
                        if app.project != nil { DocTabBar() }
                        Workspace()
                    }.background(Theme.docBg)
                }
            }
            StatusBar()
        }.ignoresSafeArea(.container, edges: .top)
    }
}

/// Access-style title bar: light chrome, Access icon + Quick Access toolbar, title text, settings.
struct QuickAccessBar: View {
    @EnvironmentObject var app: AppState
    var titleText: String {
        guard let d = app.document else { return "Access" }
        let year = d.format.replacingOccurrences(of: "V", with: "")
        _ = app.navVersion                                              // refresh after File ▸ Info ▸ Database Properties
        let appTitle = d.project.properties.title.trimmingCharacters(in: .whitespaces)       // Application Title
        if !appTitle.isEmpty { return "\(appTitle)\(d.isReadOnly ? " (Read-Only)" : "")  -  Access" }
        return "\(d.url.deletingPathExtension().lastPathComponent) : Database- \(d.url.path) (\(d.url.pathExtension.lowercased() == "mdb" ? "Access 2000 file format" : "Access 2007 - 2016 file format"))\(d.isReadOnly ? " [Read-Only]" : "")  -  Access"
    }
    var body: some View {
        HStack(spacing: 2) {
            Spacer().frame(width: 76)   // traffic lights
            ZStack { RoundedRectangle(cornerRadius: 3).fill(Theme.accent); Text("A").font(.system(size: 12, weight: .bold)).foregroundColor(.white) }.frame(width: 18, height: 18).padding(.trailing, 6)
            qbtn("doc.badge.plus", "New Database (⌘N)") { app.newDatabase() }
            qbtn("folder", "Open Database (⌘O)") { app.openDatabase() }
            qbtn("square.and.arrow.down", "Save (⌘S)") { app.saveActive() }
            qbtn("arrow.uturn.backward", "Undo (⌘Z)") { app.undo() }
            qbtn("arrow.uturn.forward", "Redo (⇧⌘Z)") { app.redo() }
            qbtn("play.fill", "Run (⌘R)") { app.command("run") }
            AccessMenuButton(entries: { [
                MenuEntry(title: "Datasheet View", icon: "tablecells", large: true, action: { app.command("view.datasheet") }), MenuEntry(title: "Design View", icon: "ruler", large: true, action: { app.command("view.design") }),
                MenuEntry(title: "Form View", icon: "rectangle.and.pencil.and.ellipsis", large: true, action: { app.command("view.form") }), MenuEntry(title: "Layout View", icon: "square.grid.2x2", large: true, action: { app.command("view.layout") })] }) {
                AccessIcon(name: "rectangle.split.3x1", size: 15, color: Theme.text).frame(width: 26, height: 24)
            }.help("View / Design mode")
            qbtn("square.and.arrow.down.on.square", "Import") { app.command("import.csv") }
            qbtn("square.and.arrow.up.on.square", "Export") { app.command("export.csv") }
            Spacer(minLength: 20)
            Text(titleText).font(.system(size: 12)).foregroundColor(Theme.text).lineLimit(1).truncationMode(.middle)
            Spacer(minLength: 20)
            qbtn("gearshape", "Application Settings (⌘,)") { app.sheet = .prefs }
            Spacer().frame(width: 6)
        }
        .frame(height: 40).background(Theme.chrome)
    }
    func qbtn(_ icon: String, _ help: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { AccessIcon(name: icon, size: 15).frame(width: 26, height: 24) }.buttonStyle(.plain).help(help)
    }
}

/// Tabbed documents strip.
struct DocTabBar: View {
    @EnvironmentObject var app: AppState
    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 0) {
                ForEach(app.tabs) { t in
                    let sel = app.activeTab == t.id
                    HStack(spacing: 6) {
                        AccessIcon(name: t.icon, size: 15)
                        Text(t.title).font(.system(size: 12)).foregroundColor(Theme.text)
                        AccessIcon(name: "xmark", size: 11, color: Theme.groupLabel).frame(width: 14, height: 14)
                            .contentShape(Rectangle()).onTapGesture { app.close(t.id) }
                    }
                    .padding(.horizontal, 12).frame(height: 28)
                    .background(sel ? Color.white : Color.clear)
                    .overlay(alignment: .top) { if sel { Rectangle().fill(Theme.accent).frame(height: 2) } }
                    .overlay(alignment: .trailing) { Rectangle().fill(Theme.ribbonBorder).frame(width: 1).padding(.vertical, 6) }
                    .contentShape(Rectangle())
                    .onTapGesture { app.activeTab = t.id; app.ribbonTab = app.defaultRibbonTab(for: t.kind) }
                    .accessContextMenu { [MenuEntry(title: "Save", icon: "square.and.arrow.down", action: { app.saveActive() }), .divider,
                                          MenuEntry(title: "Close", icon: "xmark", action: { app.close(t.id) }),
                                          MenuEntry(title: "Close All", action: { for x in app.tabs { app.close(x.id) } }),
                                          MenuEntry(title: "Close All But This", action: { for x in app.tabs where x.id != t.id { app.close(x.id) } })] }
                }
            }
        }.frame(height: 28).background(Theme.docBg)
    }
}

struct Workspace: View {
    @EnvironmentObject var app: AppState
    var body: some View {
        ZStack {
            if app.project == nil {
                VStack(spacing: 12) {
                    AccessIcon(name: "cylinder.split.1x2", size: 59, color: Theme.accent)
                    Text("Access Alternative").font(.system(size: 22, weight: .light))
                    Text("Create or open a database to begin").foregroundColor(.secondary)
                    HStack { Button("New Database…") { app.newDatabase() }; Button("Open Database…") { app.openDatabase() } }
                    if !app.recent.isEmpty { VStack(alignment: .leading, spacing: 3) { Text("Recent").font(.headline); ForEach(app.recent, id: \.self) { u in Button(u.lastPathComponent) { app.open(url: u) }.buttonStyle(.link) } }.padding(.top, 10) }
                }
            } else if app.tabs.isEmpty {
                Theme.docBg
            } else {
                // keep each document alive so edits aren't lost when switching tabs
                ForEach(app.tabs) { t in
                    DocumentView(tab: t).opacity(app.activeTab == t.id ? 1 : 0).allowsHitTesting(app.activeTab == t.id).zIndex(app.activeTab == t.id ? 1 : 0)
                }
            }
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct DocumentView: View {
    @EnvironmentObject var app: AppState
    let tab: DocTab
    var body: some View {
        let c = app.controller(for: tab.id)
        Group {
            switch tab.kind {
            case .datasheet(let n): DatasheetDoc(table: n, controller: c)
            case .tableDesign(let n): TableDesignView(table: n, controller: c)
            case .query(let n): QueryDocView(name: n, controller: c, startInSQL: false)
            case .sql(let n): QueryDocView(name: n, controller: c, startInSQL: true)
            case .relationships: RelationshipsView(controller: c)
            case .form(let n): FormDocView(name: n, controller: c, design: false)
            case .formDesign(let n): FormDocView(name: n, controller: c, design: true)
            case .report(let n): ReportDocView(name: n, controller: c)
            case .macro(let n): MacroDocView(name: n, controller: c)
            case .module(let n): ModuleDocView(name: n, controller: c)
            }
        }.environmentObject(c)
    }
}

struct StatusBar: View {
    @EnvironmentObject var app: AppState
    var modeLabel: String {
        switch app.activeDoc?.kind {
        case .datasheet?: return "Datasheet View"; case .tableDesign?: return "Design view.  F6 = Switch panes.  F1 = Help."; case .query?, .sql?: return "Query Design"
        case .form?: return "Form View"; case .formDesign?: return "Design View"; case .report?: return "Report"; case .relationships?: return "Ready"
        case .macro?: return "Macro"; case .module?: return "Script"; default: return "Ready" }
    }
    var active: Int {   // 0 datasheet, 1 form, 2 design
        switch app.activeDoc?.kind { case .datasheet?: return 0; case .form?: return 1; case .tableDesign?, .formDesign?: return 2; default: return -1 }
    }
    var body: some View {
        HStack(spacing: 8) {
            Text(app.tabs.isEmpty ? app.statusText : modeLabel).font(.system(size: 11)).foregroundColor(Theme.text)
            if !app.tabs.isEmpty { Text("•  " + app.statusText).font(.system(size: 11)).foregroundColor(Theme.groupLabel) }
            Spacer()
            if app.project != nil, active >= 0 || { if case .report? = app.activeDoc?.kind { return true }; return false }() {
                Text("−").font(.system(size: 13)).onTapGesture { app.zoom = max(0.5, app.zoom - 0.1) }
                Slider(value: $app.zoom, in: 0.5...2.0).frame(width: 110).controlSize(.mini).tint(Theme.accent)
                Text("+").font(.system(size: 13)).onTapGesture { app.zoom = min(2.0, app.zoom + 0.1) }
                Text("\(Int((app.zoom * 100).rounded()))%").font(.system(size: 11)).foregroundColor(Theme.groupLabel).frame(width: 40, alignment: .trailing)
            }
            if app.project != nil {
                sb("tablecells", "Datasheet View", 0) { app.command("view.datasheet") }
                sb("rectangle.and.pencil.and.ellipsis", "Form View", 1) { app.command("view.form") }
                sb("ruler", "Design View", 2) { app.command("view.design") }
            }
        }.padding(.horizontal, 10).frame(height: 30).background(Theme.statusBg).overlay(alignment: .top) { Rectangle().fill(Theme.ribbonBorder).frame(height: 1) }
    }
    func sb(_ icon: String, _ help: String, _ idx: Int, _ a: @escaping () -> Void) -> some View {
        Button(action: a) { Image(systemName: icon).font(.system(size: 12)).foregroundColor(Theme.text).frame(width: 26, height: 20) }.buttonStyle(.plain)
            .background(RoundedRectangle(cornerRadius: 2).fill(active == idx ? Theme.pressed : Color.clear)).help(help)
    }
}

/// File menu "Backstage": light rail with icons (Home, New, Open, Info, Save, Save As, Print, Close, Options), like Access 365.
struct Backstage: View {
    @EnvironmentObject var app: AppState
    @State private var page = "home"
    var greeting: String { let h = Calendar.current.component(.hour, from: Date()); return h < 12 ? "Good morning" : (h < 18 ? "Good afternoon" : "Good evening") }
    func item(_ id: String, _ title: String, _ icon: String, action: (() -> Void)? = nil) -> some View {
        HStack(spacing: 10) { Image(systemName: icon).font(.system(size: 14, weight: .light)).frame(width: 20); Text(title).font(.system(size: 13)) }
            .foregroundColor(Theme.text).padding(.leading, 12).frame(maxWidth: .infinity, alignment: .leading).frame(height: 38)
            .overlay(page == id ? Rectangle().stroke(Color.black, lineWidth: 2) : nil).contentShape(Rectangle())
            .onTapGesture { if let a = action { a() } else { page = id } }
    }
    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 2) {
                Button { app.showBackstage = false } label: { AccessIcon(name: "arrow.left.circle", size: 27, color: Theme.text) }.buttonStyle(.plain).padding(.leading, 14).padding(.top, 40).padding(.bottom, 18)
                item("home", "Home", "house"); item("new", "New", "plus.circle"); item("open", "Open", "folder")
                Rectangle().fill(Color(white: 0.75)).frame(height: 1).padding(.horizontal, 14).padding(.vertical, 8)
                item("info", "Info", "info.circle"); item("save", "Save", "square.and.arrow.down", action: { app.showBackstage = false; app.saveActive() })
                item("saveas", "Save As", "square.and.arrow.down.on.square"); item("print", "Print", "printer"); item("close", "Close", "xmark", action: { app.showBackstage = false; app.closeDatabase() })
                Spacer()
                Rectangle().fill(Color(white: 0.75)).frame(height: 1).padding(.horizontal, 14)
                item("options", "Options", "slider.horizontal.3", action: { app.showBackstage = false; app.sheet = .prefs })
                Spacer().frame(height: 14)
            }.frame(width: 190).frame(maxHeight: .infinity).background(LinearGradient(colors: [Color(hex: 0xEFEEE8), Color(hex: 0xE4EAE0)], startPoint: .top, endPoint: .bottom))
            VStack(alignment: .leading, spacing: 0) {
                Text(page == "home" ? greeting : (page == "new" ? "New" : (page == "open" ? "Open" : (page == "saveas" ? "Save As" : (page == "print" ? "Print" : "Info"))))).font(.system(size: 26, weight: .semibold)).foregroundColor(Theme.text).padding(.leading, 44).padding(.top, 28).frame(height: 84, alignment: .topLeading)
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        switch page {
                        case "home": HomeSections.newSection(app: app); HomeSections(page: "home", pills: true)
                        case "new": HomeSections.newSection(app: app)
                        case "open": Button("Open Read-Only…") { app.showBackstage = false; DispatchQueue.main.async { app.openDatabaseReadOnly() } }; HomeSections(page: "open", pills: true)
                        case "info": infoPage
                        case "saveas":
                            HStack(spacing: 12) { Button("Save Object As…") { app.showBackstage = false; app.command("file.saveobjectas") }.disabled(app.activeDoc == nil); Button("Save Database As…") { app.showBackstage = false; app.saveAs() }; Button("Back Up Database…") { app.showBackstage = false; app.backupDatabase() }; Button("Restore Backup…") { app.showBackstage = false; app.restoreDatabase() } }
                            Text("Databases are Microsoft Access files (.accdb / .mdb); a backup is simply another Access file.").font(.system(size: 12)).foregroundColor(Theme.groupLabel)
                        case "print":
                            Text("Prints the object that is open: a report as designed; a table, query or form as a columnar report of its records.").font(.system(size: 13)).foregroundColor(Theme.text)
                            HStack(spacing: 12) {
                                Button("Print…") { app.showBackstage = false; DispatchQueue.main.async { app.printActive(preview: false) } }
                                Button("Print Preview") { app.showBackstage = false; DispatchQueue.main.async { app.printActive(preview: true) } }
                            }.disabled(app.activeDoc == nil)
                            if app.activeDoc == nil { Text("Open an object first.").font(.system(size: 12)).foregroundColor(Theme.groupLabel) }
                        default: EmptyView()
                        }
                    }.padding(.horizontal, 44).padding(.bottom, 30)
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity).background(Color(hex: 0xF7F7F7))
        }
    }
    @ViewBuilder var infoPage: some View {
        if let d = app.document {
            let sz = ((try? FileManager.default.attributesOfItem(atPath: d.url.path))?[.size] as? Int64) ?? 0
            Text(d.url.deletingPathExtension().lastPathComponent).font(.system(size: 20)).foregroundColor(Theme.text)
            Text(d.url.path).font(.system(size: 12)).foregroundColor(Theme.groupLabel).textSelection(.enabled)
            Text("\(ByteCountFormatter.string(fromByteCount: sz, countStyle: .file))  •  Access \(d.format.replacingOccurrences(of: "V", with: "")) file format  •  \(d.isDirty ? "Unsaved changes" : "All changes saved")").font(.system(size: 12)).foregroundColor(Theme.groupLabel)
            Divider()
            HStack(alignment: .top, spacing: 30) {
                VStack(alignment: .leading, spacing: 4) { Button("Compact & Repair Database") { app.showBackstage = false; app.command("tools.compact") }; Text("Rewrites the database file and removes unused space.").font(.system(size: 11)).foregroundColor(Theme.groupLabel) }
                VStack(alignment: .leading, spacing: 4) { Button("Database Properties…") { app.showBackstage = false; app.command("tools.properties") }; Text("Title, author, company, comments and compact-on-close.").font(.system(size: 11)).foregroundColor(Theme.groupLabel) }
                VStack(alignment: .leading, spacing: 4) { Button("Database Statistics") { app.showBackstage = false; app.sheet = .stats }; Text("Tables, record counts, fields and indexes.").font(.system(size: 11)).foregroundColor(Theme.groupLabel) }
            }
        }
    }
}
