import SwiftUI
import AppKit

/// One row of an Access-style menu.
struct MenuEntry: Identifiable {
    let id = UUID()
    var title: String = ""
    var icon: String? = nil
    var enabled = true
    var checked = false
    var bold = false
    var kind: Kind = .item
    var shortcut: String? = nil
    var large = false                      // View-style row: big boxed icon + bold label
    var tint: Color? = nil
    var action: () -> Void = {}
    var submenu: [MenuEntry]? = nil          // shows a › arrow and opens a flyout beside the item
    enum Kind { case item, divider, header }
    static var divider: MenuEntry { var e = MenuEntry(); e.kind = .divider; return e }
    static func header(_ t: String) -> MenuEntry { var e = MenuEntry(); e.kind = .header; e.title = t; return e }
}

/// Draws and presents menus the way Access does: a white flyout with a thin grey border, small corner radius,
/// an icon gutter and a light-grey hover, instead of the native macOS menu.
final class AccessMenuController {
    static let shared = AccessMenuController()
    private var panel: NSPanel?
    private var childPanel: NSPanel?
    private var eventMonitors: [Any] = []
    private var observers: [NSObjectProtocol] = []

    var isOpen: Bool { panel != nil }
    var windowNumber: Int? { panel?.windowNumber }

    /// `topLeft` is in screen coordinates (origin bottom-left).
    func show(_ entries: [MenuEntry], topLeft: NSPoint, minWidth: CGFloat = 200) {
        close()
        guard !entries.isEmpty else { return }
        let view = AccessMenuView(entries: entries, minWidth: minWidth, dismiss: { [weak self] in self?.close() }, openSub: { [weak self] sub, frame in self?.showChild(sub, anchor: frame) }, hoverPlain: { [weak self] in self?.closeChild() })
        let host = NSHostingView(rootView: view)
        host.setFrameSize(host.fittingSize)
        let size = host.fittingSize
        let p = NSPanel(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.isFloatingPanel = true; p.level = .popUpMenu; p.backgroundColor = .clear; p.isOpaque = false; p.hasShadow = true
        p.contentView = host
        // position, clamped to the screen
        var origin = NSPoint(x: topLeft.x, y: topLeft.y - size.height)
        if let scr = NSScreen.screens.first(where: { $0.frame.contains(topLeft) }) ?? NSScreen.main {
            let f = scr.visibleFrame
            if origin.x + size.width > f.maxX { origin.x = f.maxX - size.width - 4 }
            if origin.x < f.minX { origin.x = f.minX + 4 }
            if origin.y < f.minY { origin.y = min(topLeft.y, f.maxY) - 0 ; origin.y = max(f.minY + 4, topLeft.y - size.height); if origin.y < f.minY { origin.y = f.minY + 4 } }
        }
        p.setFrameOrigin(origin)
        p.orderFrontRegardless()
        panel = p
        eventMonitors.append(NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown, .keyDown]) { [weak self] e in
            guard let self = self, let panel = self.panel else { return e }
            if e.type == .keyDown { if e.keyCode == 53 { self.close(); return nil }; return e }
            if e.window === panel || e.window === self.childPanel { return e }
            self.close(); return e
        } as Any)
        eventMonitors.append(NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in self?.close() } as Any)
        observers.append(NotificationCenter.default.addObserver(forName: NSApplication.didResignActiveNotification, object: nil, queue: .main) { [weak self] _ in self?.close() })
    }

    func closeChild() { childPanel?.orderOut(nil); childPanel = nil }
    /// Opens a flyout to the right of the parent menu item (`anchor` is the item's frame in the parent's content coordinates, y down).
    func showChild(_ entries: [MenuEntry], anchor: CGRect) {
        guard let parent = panel, !entries.isEmpty else { return }
        closeChild()
        let view = AccessMenuView(entries: entries, minWidth: 190, dismiss: { [weak self] in self?.close() }, openSub: { _, _ in }, hoverPlain: {})
        let host = NSHostingView(rootView: view); host.setFrameSize(host.fittingSize)
        let size = host.fittingSize
        let p = NSPanel(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.isFloatingPanel = true; p.level = .popUpMenu; p.backgroundColor = .clear; p.isOpaque = false; p.hasShadow = true; p.contentView = host
        var x = parent.frame.maxX - 10; let topY = parent.frame.maxY - anchor.minY + 2
        if let scr = NSScreen.main { let f = scr.visibleFrame; if x + size.width > f.maxX { x = parent.frame.minX - size.width + 10 } }
        p.setFrameOrigin(NSPoint(x: x, y: max(8, topY - size.height))); p.orderFrontRegardless(); childPanel = p
    }
    func close() {
        closeChild()
        panel?.orderOut(nil); panel = nil
        for m in eventMonitors { NSEvent.removeMonitor(m) }; eventMonitors = []
        for o in observers { NotificationCenter.default.removeObserver(o) }; observers = []
    }
}

struct AccessMenuView: View {
    let entries: [MenuEntry]; let minWidth: CGFloat; let dismiss: () -> Void
    var openSub: (([MenuEntry], CGRect) -> Void)? = nil
    var hoverPlain: (() -> Void)? = nil
    @State private var hover: UUID?
    @State private var frames: [UUID: CGRect] = [:]
    static let iconBlue = Color(hex: 0x3B6BA5)
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(entries) { e in
                switch e.kind {
                case .divider: Rectangle().fill(Color(hex: 0xE1DFDD)).frame(height: 1).padding(.vertical, 3).padding(.horizontal, 4)
                case .header: Text(e.title).font(.system(size: 12.5)).foregroundColor(Color(hex: 0x3B3A4A)).padding(.horizontal, 12).frame(height: 25).frame(maxWidth: .infinity, alignment: .leading).background(Color(hex: 0xD9D7E7))
                case .item: item(e)
                }
            }
        }
        .coordinateSpace(name: "accessMenu").onPreferenceChange(MenuFrameKey.self) { frames = $0 }
        .padding(.vertical, 3).frame(minWidth: minWidth, alignment: .leading).fixedSize()
        .background(RoundedRectangle(cornerRadius: 5).fill(Color.white))
        .overlay(RoundedRectangle(cornerRadius: 5).stroke(Color(hex: 0xC6C6C6), lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 5))
        .padding(6)   // room for the window shadow
    }

    @ViewBuilder func item(_ e: MenuEntry) -> some View {
        let on = hover == e.id && e.enabled
        HStack(spacing: 0) {
            if e.large {
                ZStack {
                    RoundedRectangle(cornerRadius: 2).stroke(e.checked ? Color.black : Color.clear, lineWidth: 2).frame(width: 34, height: 34)
                    if let ic = e.icon { Image(systemName: ic).font(.system(size: 22, weight: .light)).foregroundColor(Theme.text) }
                }.frame(width: 50)
                Text(e.title).font(.system(size: 12.5, weight: .semibold))
            } else {
                ZStack {
                    if e.checked { RoundedRectangle(cornerRadius: 2).fill(Color(hex: 0xF08A94)).frame(width: 18, height: 18); AccessIcon(name: "checkmark", size: 13, color: .white) }
                    else if let ic = e.icon { Image(systemName: ic).font(.system(size: 14, weight: .light)).foregroundColor(e.enabled ? (e.tint ?? Self.iconBlue) : Theme.textDisabled) }
                }.frame(width: 36)
                Text(e.title).font(.system(size: 12.5, weight: e.bold ? .semibold : .regular)).lineLimit(1)
            }
            Spacer(minLength: 28)
            if let s = e.shortcut { Text(s).font(.system(size: 11)).foregroundColor(Theme.groupLabel).padding(.trailing, 12) }
            if e.submenu != nil { Image(systemName: "chevron.right").font(.system(size: 9, weight: .semibold)).foregroundColor(Theme.text).padding(.trailing, 10) }
        }
        .foregroundColor(e.enabled ? Theme.text : Theme.textDisabled)
        .frame(height: e.large ? 40 : 27)
        .background(on ? Color(hex: 0xE9E8F2) : Color.clear)
        .contentShape(Rectangle())
        .background(GeometryReader { g in Color.clear.preference(key: MenuFrameKey.self, value: [e.id: g.frame(in: .named("accessMenu"))]) })
        .onHover { inside in
            hover = inside ? e.id : (hover == e.id ? nil : hover)
            if inside { if let sub = e.submenu, e.enabled, let f = frames[e.id] { openSub?(sub, f) } else { hoverPlain?() } }
        }
        .onTapGesture { if e.enabled { if let sub = e.submenu { if let f = frames[e.id] { openSub?(sub, f) } } else { dismiss(); DispatchQueue.main.async { e.action() } } } }
    }
}

// MARK: anchoring helpers
final class AnchorBox { weak var view: NSView? }
struct AnchorView: NSViewRepresentable {
    let box: AnchorBox
    func makeNSView(context: Context) -> NSView { let v = NSView(); box.view = v; return v }
    func updateNSView(_ v: NSView, context: Context) { box.view = v }
}

/// Button that opens an Access-style menu below itself (replaces SwiftUI `Menu`).
struct AccessMenuButton<Label: View>: View {
    let entries: () -> [MenuEntry]
    var minWidth: CGFloat = 200
    @ViewBuilder var label: () -> Label
    @State private var box = AnchorBox()
    var body: some View {
        Button {
            guard let v = box.view, let w = v.window else { return }
            let r = w.convertToScreen(v.convert(v.bounds, to: nil))
            AccessMenuController.shared.show(entries(), topLeft: NSPoint(x: r.minX - 6, y: r.minY + 2), minWidth: minWidth)
        } label: { label() }
        .buttonStyle(.plain).background(AnchorView(box: box))
    }
}

/// Right-click menu (replaces `.contextMenu`).
struct RightClickCatcher: NSViewRepresentable {
    let entries: () -> [MenuEntry]
    func makeNSView(context: Context) -> RCView { let v = RCView(); v.provider = entries; return v }
    func updateNSView(_ v: RCView, context: Context) { v.provider = entries }
    final class RCView: NSView {
        var provider: (() -> [MenuEntry])?
        private var monitor: Any?
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        override func viewDidMoveToWindow() {
            if let m = monitor { NSEvent.removeMonitor(m); monitor = nil }
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .rightMouseDown) { [weak self] e in
                guard let self = self, let w = self.window, e.window === w, !self.isHiddenOrHasHiddenAncestor else { return e }
                let p = self.convert(e.locationInWindow, from: nil)
                guard self.bounds.contains(p), let items = self.provider?(), !items.isEmpty else { return e }
                AccessMenuController.shared.show(items, topLeft: NSEvent.mouseLocation)
                return nil
            }
        }
        deinit { if let m = monitor { NSEvent.removeMonitor(m) } }
    }
}
extension View {
    func accessContextMenu(_ entries: @escaping () -> [MenuEntry]) -> some View { background(RightClickCatcher(entries: entries)) }
}

/// Drop-in replacement for pop-up `Picker`s: Access-style combo box.
struct AccessPicker<T: Hashable>: View {
    @Binding var selection: T
    let options: [(String, T)]
    var width: CGFloat? = nil
    var plain = false          // grid-cell look: no border, arrow only while the pointer is over it
    @State private var hover = false
    var body: some View {
        AccessMenuButton(entries: { options.map { o in var e = MenuEntry(title: o.0); e.checked = (o.1 == selection); e.action = { selection = o.1 }; return e } }, minWidth: width ?? 140) {
            HStack(spacing: 4) {
                Text(options.first(where: { $0.1 == selection })?.0 ?? "").font(.system(size: plain ? 11 : 12)).foregroundColor(Theme.text).lineLimit(1)
                Spacer(minLength: 2)
                if !plain || hover { AccessIcon(name: "chevron.down", size: 11, color: Theme.groupLabel) }
            }.padding(.horizontal, plain ? 0 : 5).frame(height: plain ? 16 : 20).frame(maxWidth: width ?? .infinity).background(plain ? Color.clear : Color.white).overlay(plain ? nil : Rectangle().stroke(Color(white: 0.72), lineWidth: 1))
            .onHover { hover = $0 }
        }.frame(width: width)
    }
}


/// Undo/redo + dirty tracking for design documents. Wire a design model (form, report, macro, query) to the active document.
struct UndoTracking<T: Equatable>: ViewModifier {
    @Binding var value: T
    let controller: DocController
    @State private var past: [T] = []
    @State private var future: [T] = []
    @State private var last: T?
    @State private var applying = false
    @State private var born = Date()
    func body(content: Content) -> some View {
        content
            .onChange(of: value) { new in
                if applying { applying = false; last = new; return }
                if Date().timeIntervalSince(born) < 1.0 { last = new; return }      // ignore the initial load
                if let l = last, l != new { past.append(l); if past.count > 200 { past.removeFirst() }; future = []; controller.dirty = true }
                last = new
            }
            .onAppear {
                born = Date(); last = value
                controller.undo = { if let p = past.popLast() { future.append(value); applying = true; value = p; controller.dirty = true } }
                controller.redo = { if let f = future.popLast() { past.append(value); applying = true; value = f; controller.dirty = true } }
            }
    }
}
extension View { func undoTracking<T: Equatable>(_ value: Binding<T>, _ controller: DocController) -> some View { modifier(UndoTracking(value: value, controller: controller)) } }

struct MenuFrameKey: PreferenceKey { static let defaultValue: [UUID: CGRect] = [:]; static func reduce(value: inout [UUID: CGRect], nextValue: () -> [UUID: CGRect]) { value.merge(nextValue()) { $1 } } }
