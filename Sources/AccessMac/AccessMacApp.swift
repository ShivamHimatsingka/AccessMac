import SwiftUI
import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    override init() { super.init(); UserDefaults.standard.register(defaults: ["NSQuitAlwaysKeepsWindows": false, "ApplePersistenceIgnoreState": true]) }   // no window restoration / crash-restore prompt
    func applicationDidFinishLaunching(_ n: Notification) {
        NSApp.appearance = NSAppearance(named: .aqua)   // the Access look is light; keeps system dark mode from turning default text white
        NSApp.setActivationPolicy(.regular); NSApp.activate(ignoringOtherApps: true)
        DispatchQueue.main.async { NSApp.windows.first?.isMovableByWindowBackground = false }
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ s: NSApplication) -> Bool { true }
    /// Everything must be in the Access file before the app exits.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        let st = AppState.shared
        if st.document != nil { return st.closeCurrent() ? .terminateNow : .terminateCancel }
        return .terminateNow
    }
}

@main
struct AccessMacApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate
    @StateObject var state = AppState.shared

    var body: some Scene {
        WindowGroup("Access Alternative") {
            ContentView().environmentObject(state).frame(minWidth: 1000, minHeight: 640)
                .onOpenURL { state.open(url: $0) }
                .onAppear { state.handleLaunchArguments() }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1360, height: 860)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("New Database…") { state.newDatabase() }.keyboardShortcut("n")
                Button("Open Database…") { state.openDatabase() }.keyboardShortcut("o")
                Button("New Sample Database…") { state.newSampleDatabase() }
                Menu("Open Recent") { ForEach(state.recent, id: \.self) { u in Button(u.lastPathComponent) { state.open(url: u) } } }
                Divider()
                Button("Close Database") { state.closeDatabase() }
                Button("Save Database As…") { state.saveAs() }.keyboardShortcut("s", modifiers: [.command, .shift])
            }
            CommandGroup(replacing: .saveItem) { Button("Save") { state.saveActive() }.keyboardShortcut("s") }
            CommandGroup(replacing: .undoRedo) {
                Button("Undo") { state.undo() }.keyboardShortcut("z")
                Button("Redo") { state.redo() }.keyboardShortcut("z", modifiers: [.command, .shift])
            }
            CommandMenu("Database") {
                Button("Run") { state.command("run") }.keyboardShortcut("r")
                Button("Find…") { state.command("find") }.keyboardShortcut("f")
                Button("Find and Replace…") { state.command("replace") }.keyboardShortcut("h", modifiers: [.command, .option])
                Divider()
                Button("Relationships") { state.command("tools.relationships") }
                Button("Compact & Repair") { state.command("tools.compact") }
                Button("Back Up…") { state.command("tools.backup") }
                Button("Documenter") { state.command("tools.documenter") }
                Button("Split Database…") { state.command("tools.split") }
                Button("Database Properties…") { state.command("tools.properties") }
                Divider()
                Button("Design View") { state.command("view.design") }.keyboardShortcut("e", modifiers: [.command])
                Button("Datasheet View") { state.command("view.datasheet") }.keyboardShortcut("d", modifiers: [.command, .option])
            }
            CommandGroup(replacing: .printItem) {
                Button("Print…") { state.printActive(preview: false) }.keyboardShortcut("p")
                Button("Print Preview") { state.printActive(preview: true) }.keyboardShortcut("p", modifiers: [.command, .shift])
            }
            CommandGroup(after: .appSettings) { Button("Settings…") { state.sheet = .prefs }.keyboardShortcut(",") }
        }
    }
}
