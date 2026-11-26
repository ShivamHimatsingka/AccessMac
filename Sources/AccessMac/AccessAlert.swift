import SwiftUI
import AppKit

/// Access-style message box with the same call shape as NSAlert: white panel, red border + red title,
/// warning glyph, red default button. Runs modally.
final class AccessAlert {
    var messageText = ""
    var informativeText = ""
    var alertStyle: NSAlert.Style = .informational
    var accessoryView: NSView?
    var window: NSWindow? { panel }
    private var titles: [String] = []
    private var panel: KeyPanel?

    @discardableResult func addButton(withTitle t: String) -> NSButton? { titles.append(t); return nil }

    @discardableResult
    func runModal() -> NSApplication.ModalResponse {
        if titles.isEmpty { titles = ["OK"] }
        NSLog("ACCESSALERT: %@ — %@", messageText, informativeText)
        if ProcessInfo.processInfo.environment["ACCESSMAC_AUTOMATION"] != nil { return .alertFirstButtonReturn }   // automation: never block on dialogs
        var result = NSApplication.ModalResponse.alertFirstButtonReturn
        let view = AccessAlertView(title: messageText, message: informativeText, style: alertStyle, buttons: titles, accessory: accessoryView) { idx in
            result = NSApplication.ModalResponse(rawValue: NSApplication.ModalResponse.alertFirstButtonReturn.rawValue + idx)
            NSApp.stopModal()
        }
        let host = NSHostingView(rootView: view)
        let size = host.fittingSize
        let p = KeyPanel(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered, defer: false)
        p.isFloatingPanel = true; p.level = .modalPanel; p.backgroundColor = .clear; p.isOpaque = false; p.hasShadow = true
        p.isMovableByWindowBackground = true
        p.contentView = host; panel = p
        if let w = NSApp.mainWindow ?? NSApp.windows.first(where: { $0.isVisible }) {
            p.setFrameOrigin(NSPoint(x: w.frame.midX - size.width / 2, y: w.frame.midY - size.height / 2 + 40))
        } else { p.center() }
        p.makeKeyAndOrderFront(nil)
        if let acc = accessoryView, let first = acc.subviews.first(where: { $0 is NSTextField }) ?? (acc is NSTextField ? acc : nil) { p.makeFirstResponder(first) }
        NSApp.runModal(for: p)
        p.orderOut(nil)
        return result
    }
}

final class KeyPanel: NSPanel { override var canBecomeKey: Bool { true } }

private struct ViewHolder: NSViewRepresentable {
    let view: NSView
    func makeNSView(context: Context) -> NSView { view }
    func updateNSView(_ v: NSView, context: Context) {}
}

struct AccessAlertView: View {
    let title: String, message: String, style: NSAlert.Style, buttons: [String], accessory: NSView?
    let choose: (Int) -> Void
    static let red = Color(hex: 0xA4262C)
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top) {
                Text(title).font(.system(size: 20)).foregroundColor(Self.red).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 16)
                Image(systemName: "xmark").font(.system(size: 13)).foregroundColor(Theme.text).frame(width: 24, height: 24).contentShape(Rectangle())
                    .onTapGesture { choose(max(buttons.count - 1, 0)) }
            }
            HStack(alignment: .top, spacing: 16) {
                if style != .informational || true {
                    Image(systemName: style == .critical ? "xmark.octagon.fill" : (style == .informational ? "info.circle.fill" : "exclamationmark.triangle.fill"))
                        .font(.system(size: 30)).foregroundColor(style == .critical ? Color(hex: 0xC42B1C) : (style == .informational ? Color(hex: 0x2F6EB5) : Color(hex: 0xF2B01E))).padding(.top, 2)
                }
                Text(message).font(.system(size: 13)).foregroundColor(Theme.text).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
            }.padding(.top, 18)
            if let a = accessory { ViewHolder(view: a).frame(width: max(a.frame.width, 260), height: max(a.frame.height, 24)).padding(.top, 14).padding(.leading, 46) }
            HStack(spacing: 8) {
                Spacer()
                ForEach(Array(buttons.enumerated()), id: \.offset) { i, t in
                    Button { choose(i) } label: {
                        Text(t).font(.system(size: 13)).foregroundColor(i == 0 ? .white : Theme.text).frame(minWidth: 76).frame(height: 28)
                            .background(RoundedRectangle(cornerRadius: 4).fill(i == 0 ? Self.red : Color.white))
                            .overlay(RoundedRectangle(cornerRadius: 4).stroke(i == 0 ? Color.black.opacity(0.8) : Color(white: 0.55), lineWidth: i == 0 ? 1.5 : 1))
                    }.buttonStyle(.plain).keyboardShortcut(i == 0 ? .defaultAction : (i == buttons.count - 1 && buttons.count > 1 ? .cancelAction : KeyboardShortcut("\u{0}", modifiers: [])))
                }
            }.padding(.top, 24)
        }
        .padding(24).frame(width: 440)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.white))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Self.red, lineWidth: 1.5))
        .padding(8)
    }
}
