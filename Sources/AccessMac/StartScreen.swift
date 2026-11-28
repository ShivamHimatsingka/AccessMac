import SwiftUI
import AccessKit

/// Colors sampled from Access 365's start screen.
enum StartTheme {
    static let chrome = Color(hex: 0xE9E9E1), rail = Color(hex: 0xE8ECDB), page = Color(hex: 0xF5F5F5)
    static let accent = Color(hex: 0x9D3337), text = Color(hex: 0x262626), muted = Color(hex: 0x4A4A4A), rule = Color(hex: 0xCACACA), border = Color(hex: 0x8A8A8A)
}

/// Access-style window chrome strip: app icon + "Access".
struct StartChrome: View {
    var body: some View {
        HStack(spacing: 10) {
            Spacer().frame(width: 74)
            AccessGlyph().frame(width: 20, height: 20)
            Text("Access").font(.system(size: 13)).foregroundColor(StartTheme.text)
            Spacer()
        }.frame(height: 38).background(StartTheme.chrome)
    }
}

/// The small red Access glyph (own drawing).
struct AccessGlyph: View {
    var body: some View {
        ZStack { RoundedRectangle(cornerRadius: 4).fill(StartTheme.accent); Text("A").font(.system(size: 12, weight: .bold)).foregroundColor(.white) }
    }
}

/// Left navigation rail (Home / New / Open, Account / Options).
struct StartRail: View {
    @Binding var page: String
    var onOptions: () -> Void
    func item(_ id: String, _ title: String, _ icon: String, action: (() -> Void)? = nil) -> some View {
        let sel = page == id
        return VStack(spacing: 4) {
            Image(systemName: icon).font(.system(size: 20, weight: .light)).frame(height: 24)
            Text(title).font(.system(size: 11.5, weight: sel ? .semibold : .regular))
        }
        .foregroundColor(sel ? StartTheme.accent : StartTheme.text).frame(width: 62, height: 58)
        .overlay(alignment: .leading) { if sel { Rectangle().fill(StartTheme.accent).frame(width: 3, height: 50) } }
        .contentShape(Rectangle()).onTapGesture { if let a = action { a() } else { page = id } }
    }
    var body: some View {
        VStack(spacing: 0) {
            item("home", "Home", "house"); item("new", "New", "plus.circle"); item("open", "Open", "folder")
            Spacer()
            item("account", "Account", "person.circle", action: {}); item("options", "Options", "list.bullet.rectangle", action: onOptions)
            Spacer().frame(height: 8)
        }.frame(width: 62).frame(maxHeight: .infinity)
        .background(LinearGradient(colors: [StartTheme.chrome, StartTheme.rail.opacity(0.55)], startPoint: .top, endPoint: .bottom))
    }
}

/// What Access shows when no database is open.
struct StartScreen: View {
    @EnvironmentObject var app: AppState
    @State private var page = "home"
    var greeting: String {
        let h = Calendar.current.component(.hour, from: Date())
        return h < 12 ? "Good morning" : (h < 18 ? "Good afternoon" : "Good evening")
    }
    var body: some View {
        VStack(spacing: 0) {
            StartChrome()
            HStack(spacing: 0) {
                StartRail(page: $page) { app.sheet = .prefs }
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(page == "open" ? "Open" : (page == "new" ? "New" : greeting)).font(.system(size: 22, weight: .semibold)).foregroundColor(StartTheme.text).padding(.top, 12).padding(.bottom, 14)
                        if page != "open" { HomeSections.newSection(app: app, showTitle: page != "new") }
                        if page != "new" { HomeSections(page: page, pills: true).environmentObject(app) }
                    }.padding(.horizontal, 46).padding(.bottom, 30).frame(maxWidth: .infinity, alignment: .leading)
                }.background(StartTheme.page)
            }
        }.background(StartTheme.chrome)
    }
}

/// Template tiles + Recent/Favorites list, shared by the start screen and the File ▸ Home page.
struct HomeSections: View {
    @EnvironmentObject var app: AppState
    var page = "home"
    var pills: Bool
    @State private var search = ""
    @State private var tab = "Recent"

    static func thumb(_ accent: Color) -> AnyView {
        AnyView(VStack(spacing: 0) {
            Rectangle().fill(accent).frame(height: 7)
            ForEach(0..<9, id: \.self) { i in Rectangle().fill(i == 0 ? Color(hex: 0xDCE6F2) : (i % 2 == 0 ? Color.white : Color(hex: 0xF4F4F4))).frame(height: 8) }
        }.frame(width: 110, height: 80).overlay(Rectangle().stroke(Color(white: 0.8), lineWidth: 1)))
    }
    static func newSection(app: AppState, showTitle: Bool = true) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                HStack(spacing: 10) { Image(systemName: "chevron.down").font(.system(size: 11, weight: .semibold)); Text("New").font(.system(size: 20, weight: .semibold)) }.foregroundColor(StartTheme.text)
                Spacer()
                Text("More templates").font(.system(size: 13, weight: .semibold)).foregroundColor(StartTheme.accent)
                Image(systemName: "arrow.right").font(.system(size: 12)).foregroundColor(StartTheme.accent)
            }.padding(.bottom, 12)
            HStack(alignment: .top, spacing: 8) {
                HomeTile(title: "Blank database", selected: true, art: AnyView(ZStack { Rectangle().fill(Color.white).frame(width: 84, height: 86).overlay(Rectangle().stroke(Color(white: 0.55), lineWidth: 1))
                    Image(systemName: "cylinder.fill").font(.system(size: 34)).foregroundColor(Color(hex: 0xE8C16F)).offset(x: 24, y: 20) })) { app.newDatabase() }
                HomeTile(title: "Sales sample", art: HomeSections.thumb(StartTheme.accent)) { app.newSampleDatabase() }
                ForEach(Array(DatabaseTemplates.all.enumerated()), id: \.offset) { i, t in
                    HomeTile(title: t.name, art: HomeSections.thumb([Color(hex: 0xB4503E), Color(hex: 0x5E4A8E), Color(hex: 0xE07A2A), Color(hex: 0x5C9A3C)][i % 4])) { app.newDatabaseFromTemplate(t) }
                }
            }
        }
    }

    var list: [URL] { (tab == "Favorites" ? app.favorites : app.recent).filter { search.isEmpty || $0.lastPathComponent.localizedCaseInsensitiveContains(search) } }
    func modified(_ u: URL) -> String {
        guard let d = (try? FileManager.default.attributesOfItem(atPath: u.path))?[.modificationDate] as? Date else { return "" }
        let cal = Calendar.current; let f = DateFormatter(); f.locale = Locale(identifier: "en_US")
        if cal.isDateInToday(d) { f.dateFormat = "'Today at' h:mm a" } else if cal.isDateInYesterday(d) { f.dateFormat = "'Yesterday at' h:mm a" }
        else if let days = cal.dateComponents([.day], from: d, to: Date()).day, days < 7 { f.dateFormat = "EEE 'at' h:mm a" } else { f.dateFormat = "M/d/yyyy" }
        return f.string(from: d)
    }
    func fileIcon() -> some View {
        ZStack(alignment: .bottomLeading) {
            RoundedRectangle(cornerRadius: 2).fill(Color.white).frame(width: 22, height: 28).overlay(RoundedRectangle(cornerRadius: 2).stroke(Color(white: 0.55), lineWidth: 1)).offset(x: 6)
            RoundedRectangle(cornerRadius: 2).fill(StartTheme.accent).frame(width: 15, height: 14).overlay(Text("A").font(.system(size: 10, weight: .bold)).foregroundColor(.white)).offset(y: -4)
        }.frame(width: 30, height: 32)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center) {
                HStack(spacing: 10) {
                    ForEach(["Recent", "Favorites"], id: \.self) { t in
                        Text(t).font(.system(size: 13)).foregroundColor(tab == t ? .white : StartTheme.text).padding(.horizontal, 18).frame(height: 30)
                            .background(Capsule().fill(tab == t ? StartTheme.accent : Color.clear)).overlay(Capsule().stroke(tab == t ? Color.clear : StartTheme.border, lineWidth: 1)).onTapGesture { tab = t }
                    }
                }
                Spacer()
                HStack(spacing: 14) { Image(systemName: "magnifyingglass").font(.system(size: 14)).foregroundColor(StartTheme.text).padding(.leading, 28)
                    TextField("Search", text: $search).textFieldStyle(.plain).font(.system(size: 13)) }
                    .frame(width: 434, height: 30).background(Color.white).overlay(RoundedRectangle(cornerRadius: 3).stroke(StartTheme.border, lineWidth: 1))
            }.padding(.top, 28)
            HStack { Text("Name").font(.system(size: 12)).foregroundColor(StartTheme.muted); Spacer(); Text("Date modified").font(.system(size: 12)).foregroundColor(StartTheme.muted).frame(width: 150) }.padding(.top, 10).padding(.bottom, 6)
            Rectangle().fill(StartTheme.rule).frame(height: 1)
            if list.isEmpty {
                Text(tab == "Favorites" ? "Files you pin will appear here. Click the star next to a file in Recent." : "You haven't opened any files recently. Click Open to browse for a file.").font(.system(size: 13)).foregroundColor(StartTheme.muted).padding(.vertical, 16)
            } else {
                ForEach(list, id: \.self) { u in
                    HStack(spacing: 10) {
                        Button { app.open(url: u) } label: {
                            HStack(spacing: 10) {
                                fileIcon()
                                VStack(alignment: .leading, spacing: 2) { Text(u.deletingPathExtension().lastPathComponent).font(.system(size: 14)).foregroundColor(StartTheme.text)
                                    Text(u.deletingLastPathComponent().path.replacingOccurrences(of: "/", with: " » ").trimmingCharacters(in: .whitespaces)).font(.system(size: 12)).foregroundColor(StartTheme.muted).lineLimit(1) }
                                Spacer()
                            }.contentShape(Rectangle())
                        }.buttonStyle(.plain)
                        Text(modified(u)).font(.system(size: 12)).foregroundColor(StartTheme.muted).frame(width: 150)
                        Image(systemName: app.favorites.contains(u) ? "star.fill" : "star").font(.system(size: 13)).foregroundColor(app.favorites.contains(u) ? Color(hex: 0xE8A317) : StartTheme.muted).onTapGesture { app.toggleFavorite(u) }
                    }.padding(.vertical, 9).overlay(alignment: .bottom) { Rectangle().fill(StartTheme.rule).frame(height: 1) }
                }
            }
            HStack { Spacer(); Button { app.openDatabase() } label: { HStack(spacing: 8) { Text("More databases").font(.system(size: 13, weight: .semibold)); Image(systemName: "arrow.right").font(.system(size: 12)) }.foregroundColor(StartTheme.accent) }.buttonStyle(.plain) }.padding(.top, 16)
        }
    }
}

struct HomeTile: View {
    let title: String; var selected = false; let art: AnyView; let action: () -> Void
    @State private var hover = false
    var body: some View {
        VStack(spacing: 12) { art.frame(width: 112, height: 90); Text(title).font(.system(size: 12.5, weight: .medium)).foregroundColor(StartTheme.text).lineLimit(2).multilineTextAlignment(.center) }
            .frame(width: 166, height: 140).background(RoundedRectangle(cornerRadius: 3).fill(selected || hover ? Color(hex: 0xEBEBEB) : Color.clear))
            .overlay(RoundedRectangle(cornerRadius: 4).stroke(selected ? Color.black : Color.clear, lineWidth: 2))
            .contentShape(Rectangle()).onHover { hover = $0 }.onTapGesture(perform: action)
    }
}
