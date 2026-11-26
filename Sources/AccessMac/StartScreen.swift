import SwiftUI
import AccessKit

/// The red navigation rail used by the Access start screen and the File (Backstage) view.
struct RailItem: Identifiable { let id: String; let title: String; let icon: String? }

struct AccessRail: View {
    let items: [RailItem]
    let bottom: [RailItem]
    @Binding var selected: String
    var iconStyle: Bool                       // start screen: icon over label; backstage: plain text rows
    var onBack: (() -> Void)? = nil
    var onAction: (String) -> Void = { _ in }

    var body: some View {
        VStack(spacing: 0) {
            if let back = onBack {
                Button(action: back) { Image(systemName: "arrow.left.circle").font(.system(size: 24, weight: .light)).foregroundColor(.white) }.buttonStyle(.plain)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.leading, 18).padding(.top, 44).padding(.bottom, 14)
            } else {
                Text("Access").font(.system(size: 22, weight: .regular)).foregroundColor(.white).frame(maxWidth: .infinity).padding(.top, 40).padding(.bottom, 22)
            }
            ForEach(items) { it in row(it) }
            Spacer()
            if iconStyle { Rectangle().fill(Color.white.opacity(0.5)).frame(height: 1).padding(.horizontal, 20).padding(.bottom, 8) }
            ForEach(bottom) { it in
                Text(it.title).font(.system(size: 13)).foregroundColor(.white).frame(maxWidth: .infinity, alignment: iconStyle ? .center : .leading).padding(.leading, iconStyle ? 0 : 24).frame(height: iconStyle ? 38 : 40)
                    .background(selected == it.id && !iconStyle ? Color(hex: 0x661F21) : Color.clear).contentShape(Rectangle()).onTapGesture { selected = it.id; onAction(it.id) }
            }
            Spacer().frame(height: 14)
        }
        .frame(width: iconStyle ? 140 : 200).frame(maxHeight: .infinity).background(Color(hex: 0xA4373A))
    }

    @ViewBuilder func row(_ it: RailItem) -> some View {
        let sel = selected == it.id
        if iconStyle, let ic = it.icon {
            VStack(spacing: 8) { Image(systemName: ic).font(.system(size: 30, weight: .ultraLight)); Text(it.title).font(.system(size: 15)) }
                .foregroundColor(.white).frame(maxWidth: .infinity).frame(height: 118)
                .background(sel ? Color(hex: 0x661F21) : Color.clear).contentShape(Rectangle()).onTapGesture { selected = it.id; onAction(it.id) }
        } else {
            Text(it.title).font(.system(size: 15)).foregroundColor(.white).frame(maxWidth: .infinity, alignment: .leading).padding(.leading, 24).frame(height: 42)
                .background(sel ? Color(hex: 0x661F21) : Color.clear).contentShape(Rectangle()).onTapGesture { selected = it.id; onAction(it.id) }
        }
    }
}

/// What Access shows when no database is open.
struct StartScreen: View {
    @EnvironmentObject var app: AppState
    @State private var page = "home"
    @State private var search = ""
    @State private var tab = "Recent"

    var greeting: String {
        let h = Calendar.current.component(.hour, from: Date())
        return h < 12 ? "Good morning" : (h < 18 ? "Good afternoon" : "Good evening")
    }
    var recents: [URL] { app.recent.filter { search.isEmpty || $0.lastPathComponent.localizedCaseInsensitiveContains(search) } }

    var body: some View {
        HStack(spacing: 0) {
            AccessRail(items: [RailItem(id: "home", title: "Home", icon: "house"), RailItem(id: "new", title: "New", icon: "plus.circle"), RailItem(id: "open", title: "Open", icon: "folder")],
                       bottom: [RailItem(id: "options", title: "Options", icon: nil)], selected: $page, iconStyle: true) { id in
                if id == "open" { page = "open" }
                if id == "options" { app.sheet = .prefs; page = "home" }
            }
            VStack(alignment: .leading, spacing: 0) {
                Text(page == "open" ? "Open" : greeting).font(.system(size: 26, weight: .semibold)).foregroundColor(Theme.text).padding(.leading, 64).frame(height: 84, alignment: .leading)
                Rectangle().fill(Color(white: 0.9)).frame(height: 1)
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        if page != "open" { newSection }
                        if page != "new" { recentSection }
                    }.padding(.horizontal, 64).padding(.top, 22).padding(.bottom, 30)
                }
            }.frame(maxWidth: .infinity).background(Color.white)
        }
    }

    var newSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) { Image(systemName: "chevron.down").font(.system(size: 10)); Text("New").font(.system(size: 15)) }.padding(.bottom, 18)
            HStack(alignment: .top, spacing: 40) {
                tile("Blank database") { ZStack { RoundedRectangle(cornerRadius: 1).stroke(Color(white: 0.55), lineWidth: 1).frame(width: 74, height: 96).background(Color.white)
                        Image(systemName: "cylinder.fill").font(.system(size: 34)).foregroundColor(Color(hex: 0xE8C16F)).offset(x: 30, y: 28) } } action: { app.newDatabase() }
                tile("Sales sample") { sampleThumb } action: { app.newSampleDatabase() }
            }
            Rectangle().fill(Color(white: 0.9)).frame(height: 1).padding(.top, 26)
        }
    }
    var sampleThumb: some View {
        VStack(spacing: 0) {
            Rectangle().fill(Color(hex: 0xA4373A)).frame(height: 14)
            ForEach(0..<8, id: \.self) { i in Rectangle().fill(i % 2 == 0 ? Color.white : Color(hex: 0xF4F4F4)).frame(height: 12) }
        }.frame(width: 128, height: 112).overlay(Rectangle().stroke(Color(white: 0.8), lineWidth: 1))
    }
    func tile<C: View>(_ title: String, @ViewBuilder _ art: () -> C, action: @escaping () -> Void) -> some View {
        VStack(spacing: 14) { art().frame(width: 132, height: 124); Text(title).font(.system(size: 13, weight: .semibold)).foregroundColor(Theme.text) }
            .frame(width: 150).contentShape(Rectangle()).onTapGesture(perform: action)
    }

    var recentSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) { Image(systemName: "magnifyingglass").font(.system(size: 13)).foregroundColor(Theme.groupLabel)
                TextField("Search", text: $search).textFieldStyle(.plain).font(.system(size: 13)) }
                .padding(.horizontal, 12).frame(width: 480, height: 32).overlay(Rectangle().stroke(Color(hex: 0x949494), lineWidth: 1)).padding(.top, page == "open" ? 6 : 26)
            Text("Recent").font(.system(size: 15)).foregroundColor(Theme.text).padding(.top, 26).padding(.bottom, 6)
                .overlay(alignment: .bottom) { Rectangle().fill(Color(hex: 0xA4373A)).frame(width: 66, height: 2) }
            if recents.isEmpty {
                Text("You haven't opened any files recently. Click Open to browse for a file.").font(.system(size: 13)).foregroundColor(Theme.text).padding(.top, 16)
            } else {
                ForEach(recents, id: \.self) { u in
                    Button { app.open(url: u) } label: {
                        HStack(spacing: 12) { Image(systemName: "cylinder.split.1x2").font(.system(size: 20, weight: .light)).foregroundColor(Color(hex: 0xA4373A)).frame(width: 30)
                            VStack(alignment: .leading, spacing: 2) { Text(u.lastPathComponent).font(.system(size: 14, weight: .semibold)).foregroundColor(Theme.text)
                                Text(u.deletingLastPathComponent().path).font(.system(size: 12)).foregroundColor(Theme.groupLabel) }
                            Spacer() }.padding(.vertical, 8).padding(.horizontal, 8).contentShape(Rectangle())
                    }.buttonStyle(.plain).frame(maxWidth: 760)
                }.padding(.top, 8)
            }
            Button { app.openDatabase() } label: { HStack(spacing: 6) { Text(page == "open" ? "Browse" : "More databases").font(.system(size: 14, weight: .semibold)); Image(systemName: "arrow.right") }.foregroundColor(Color(hex: 0xA4373A)) }
                .buttonStyle(.plain).padding(.top, 22)
        }
    }
}
