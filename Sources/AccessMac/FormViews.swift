import SwiftUI
import AppKit
import AccessKit

struct BoundText: View {
    let initial: String; let multiline: Bool; let enabled: Bool; let font: Font; var align: TextAlignment = .leading; var display: ((String) -> String)? = nil; var requestFocus = false; var onFocused: () -> Void = {}; var fore: Color? = nil; var revision = 0; let onCommit: (String) -> Void
    @State private var text = ""
    @State private var editing = false
    @FocusState private var focused: Bool
    var showFormatted: Bool { display != nil && !editing && !multiline }
    var body: some View {
        Group {
            if showFormatted { Text(display?(text) ?? text).font(font).foregroundColor(fore ?? Color(NSColor.textColor)).frame(maxWidth: .infinity, alignment: align == .trailing ? .trailing : (align == .center ? .center : .leading)).contentShape(Rectangle()).onTapGesture { editing = true; DispatchQueue.main.async { focused = true } } }
            else if multiline { TextEditor(text: $text).font(font).focused($focused).scrollContentBackground(.hidden) }
            else { TextField("", text: $text).textFieldStyle(.plain).font(font).foregroundColor(fore ?? Color(NSColor.textColor)).multilineTextAlignment(align).focused($focused).onSubmit { onCommit(text) } }
        }
        .onAppear { text = initial; if requestFocus { editing = true; DispatchQueue.main.async { focused = true; onFocused() } } }.onChange(of: initial) { text = $0 }
        .onChange(of: revision) { _ in text = initial; editing = false }
        .onChange(of: requestFocus) { if $0 { editing = true; DispatchQueue.main.async { focused = true; onFocused() } } }
        .onChange(of: focused) { if !$0 { editing = false; onCommit(text) } }
        .disabled(!enabled)
    }
}

/// Renders one control in Design/Layout (static) or live (bound) mode.
struct ControlView: View {
    let c: ControlDef
    @ObservedObject var rt: FormRuntime
    let live: Bool            // true: interactive bound control
    let showData: Bool        // layout/live: show record values
    let master: FormRuntime?

    /// The first conditional-formatting rule whose expression is true for the current record.
    var activeRule: ControlRule? {
        guard showData, !c.rules.isEmpty else { return nil }
        return c.rules.first { r in !r.expression.isEmpty && ["1", "true", "-1"].contains(rt.evaluate("=" + r.expression).lowercased()) }
    }
    func ov(_ k: String) -> String? { rt.overrides[c.name]?[k] }
    func flag(_ k: String, _ dflt: Bool) -> Bool { ov(k).map { ["yes", "true", "1", "-1", "on"].contains($0.lowercased()) } ?? dflt }
    /// A control on a tab page shows only while its page is the selected one (observed here so switching pages refreshes at once).
    var onCurrentPage: Bool {
        guard !c.page.isEmpty, let tab = rt.def.controls.first(where: { $0.type == .tab }) else { return true }
        let pages = tab.options.split(separator: ";").map(String.init); return c.page == (rt.tabPage[tab.id] ?? pages.first ?? "")
    }
    var isVisible: Bool { onCurrentPage && flag("visible", c.visible) }
    var isEnabled: Bool { flag("enabled", c.enabled) }
    var fore: Color { Color(hexString: ov("forecolor") ?? activeRule?.foreColor ?? c.foreColor) }
    var font: Font {
        var f: Font = (c.fontName.isEmpty || c.fontName == "Helvetica") ? .system(size: c.fontSize) : .custom(c.fontName, size: c.fontSize)
        if c.bold || activeRule?.bold == true { f = f.bold() }; if c.italic { f = f.italic() }; return f
    }
    var frameAlign: Alignment { c.textAlign == "center" ? .center : (c.textAlign == "right" ? .trailing : .leading) }
    var textAlignmentValue: TextAlignment { c.textAlign == "center" ? .center : (c.textAlign == "right" ? .trailing : .leading) }

    var body: some View {
        let val = showData ? (c.field.hasPrefix("=") ? rt.evaluate(c.field) : rt.current(c.field)) : ""
        Group {
            switch c.type {
            case .label: Text(ov("caption") ?? c.caption).font(font).underline(c.underline).foregroundColor(fore).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: frameAlign)
            case .textBox:
                if live && !c.field.isEmpty && !c.field.hasPrefix("=") {
                    BoundText(initial: val, multiline: c.h > 40, enabled: c.enabled && rt.editable && !c.locked, font: font, align: textAlignmentValue, display: c.format.isEmpty || c.format == "General Number" ? nil : { NumberFormat.apply($0, format: c.format, decimals: c.decimals) }, requestFocus: rt.focusControl?.caseInsensitiveCompare(c.name) == .orderedSame, onFocused: { rt.focusControl = nil }, fore: fore, revision: rt.revision) { rt.commit(c.field, $0, control: c) }.padding(.horizontal, 3)
                } else { Text(showData ? NumberFormat.apply(val, format: c.format, decimals: c.decimals) : (c.field.isEmpty ? "Unbound" : c.field)).font(font).underline(c.underline).foregroundColor(showData ? fore : .secondary).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: c.h > 40 ? (c.textAlign == "center" ? .top : (c.textAlign == "right" ? .topTrailing : .topLeading)) : frameAlign).padding(.horizontal, 3) }
            case .calculated: Text(showData ? NumberFormat.apply(rt.evaluate(c.field), format: c.format, decimals: c.decimals) : (c.field.isEmpty ? "=expression" : c.field)).font(font).underline(c.underline).foregroundColor(showData ? fore : .secondary).padding(.horizontal, 3).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            case .button:
                Button { if live { rt.perform(c.onClick) } } label: {
                    Text((ov("caption") ?? c.caption).isEmpty ? "Button" : (ov("caption") ?? c.caption)).font(.system(size: c.fontSize, weight: c.bold ? .semibold : .regular)).foregroundColor(Color(hexString: ov("forecolor") ?? c.foreColor))
                        .frame(maxWidth: .infinity, maxHeight: .infinity).background(RoundedRectangle(cornerRadius: 4).fill(Color(white: 0.96))).overlay(RoundedRectangle(cornerRadius: 4).stroke(Color(white: 0.68), lineWidth: 1))
                }.buttonStyle(.plain).allowsHitTesting(live)
            case .checkBox:
                HStack { Toggle("", isOn: Binding(get: { val.lowercased() == "yes" }, set: { if live { rt.commit(c.field, $0 ? "Yes" : "No", control: c) } })).labelsHidden().disabled(!live); Spacer() }.padding(.horizontal, 4)
            case .comboBox:
                if live { AccessPicker(selection: Binding(get: { val }, set: { rt.commit(c.field, $0, control: c) }), options: [("", "")] + rt.options(for: c).map { ($0, $0) }) }
                else { HStack { Text(showData ? val : c.field).font(font); Spacer(); AccessIcon(name: "chevron.down", size: 12) }.padding(.horizontal, 4) }
            case .list:
                let opts = rt.options(for: c)
                ScrollView { VStack(alignment: .leading, spacing: 0) { ForEach(opts.isEmpty ? ["(row source)"] : opts, id: \.self) { o in Text(o).font(font).padding(.horizontal, 4).frame(maxWidth: .infinity, alignment: .leading).background(o == val ? Theme.selectionBlue : Color.clear).onTapGesture { if live { rt.commit(c.field, o, control: c) } } } } }
            case .optionGroup:
                VStack(alignment: .leading, spacing: 2) { Text(c.caption).font(.system(size: 10, weight: .semibold)); ForEach(c.options.split(separator: ";").map(String.init), id: \.self) { o in
                    HStack(spacing: 4) { Image(systemName: o == val ? "largecircle.fill.circle" : "circle").font(.system(size: 11)); Text(o).font(font) }.onTapGesture { if live { rt.commit(c.field, o, control: c) } } } }.padding(4).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            case .datePicker:
                if live { DatePicker("", selection: Binding(get: { DateParsing.date(val) ?? Date() }, set: { rt.commit(c.field, DateParsing.string($0), control: c) }), displayedComponents: .date).labelsHidden().datePickerStyle(.field) }
                else { HStack { Text(showData ? val : "Date").font(font); Spacer(); AccessIcon(name: "calendar", size: 13) }.padding(.horizontal, 4) }
            case .image:
                if showData, !c.field.isEmpty, let d = rt.blob(c.field), let img = NSImage(data: d) { Image(nsImage: img).resizable().scaledToFit().onTapGesture(count: 2) { if live { pickImage() } } }
                else if let img = NSImage(contentsOfFile: (c.caption as NSString).expandingTildeInPath) { Image(nsImage: img).resizable().scaledToFit() }
                else { VStack { AccessIcon(name: "photo", size: 25); Text(live ? "Double-click to choose image" : "Image").font(.system(size: 9)) }.foregroundColor(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity).onTapGesture(count: 2) { if live && !c.field.isEmpty { pickImage() } } }
            case .subform:
                if live, let m = master { SubformView(c: c, master: m) } else { VStack { Image(systemName: "rectangle.split.2x1"); Text("Subform: \(c.subformName.isEmpty ? "(none)" : c.subformName)").font(.system(size: 10)) }.foregroundColor(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity) }
            case .tab:
                let pages = c.options.split(separator: ";").map(String.init); let cur = rt.tabPage[c.id] ?? pages.first ?? ""
                VStack(spacing: 0) { HStack(spacing: 1) { ForEach(pages, id: \.self) { p in Text(p).font(.system(size: 11)).padding(.horizontal, 10).padding(.vertical, 3).background(p == cur ? Color.white : Color(white: 0.9)).onTapGesture { rt.tabPage[c.id] = p } }; Spacer() }; Spacer() }
            case .navigation:
                HStack(spacing: 4) { ForEach([("backward.end.fill", "action:First"), ("chevron.left", "action:Prev"), ("chevron.right", "action:Next"), ("plus", "action:New"), ("trash", "action:Delete")], id: \.1) { ic, act in
                    Button { if live { if act == "action:First" { rt.go(0) } else { _ = rt.perform(act) } } } label: { Image(systemName: ic).font(.system(size: 11)) }.buttonStyle(.bordered).allowsHitTesting(live) } }.frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(width: c.w, height: c.h)
        .help(c.controlTip)
        .simultaneousGesture(TapGesture(count: 2).onEnded { if live, c.events["OnDblClick"] != nil { rt.runControlEvent(c, "OnDblClick") } })
        .background(c.type == .label || c.type == .button ? Color.clear : Color(hexString: ov("backcolor") ?? (activeRule.flatMap { $0.backColor.isEmpty ? nil : $0.backColor }) ?? c.backColor))
        .overlay(c.type == .label || c.type == .button || c.type == .navigation ? nil : Rectangle().stroke(Color(hexString: c.borderColor), lineWidth: 1))
        .clipped().opacity(isVisible || (!live && onCurrentPage) ? 1 : 0).allowsHitTesting(live && isVisible).disabled(live && !isEnabled)
    }
    func pickImage() {
        let p = NSOpenPanel(); p.allowedContentTypes = [.image]; if p.runModal() == .OK, let u = p.url, let d = try? Data(contentsOf: u) { rt.setBlob(c.field, d) }
    }
}

extension DateParsing {
    static func date(_ s: String) -> Date? { let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd"; return f.date(from: String(s.prefix(10))) }
    static func string(_ d: Date) -> String { let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd"; return f.string(from: d) }
}

struct SubformView: View {
    let c: ControlDef; @ObservedObject var master: FormRuntime
    @State private var model: TableGridModel?
    @State private var key = ""
    @State private var version = 0
    var body: some View {
        Group {
            if let m = model { GridRepresentable(model: m, version: version, hiddenColumns: c.linkChild.isEmpty ? [] : [c.linkChild], rowMarkers: true).id(version) } else { Text("Subform not configured").foregroundColor(.secondary) }
        }.onAppear { rebuild() }.onChange(of: master.values) { _ in rebuild() }.onChange(of: master.idx) { _ in rebuild() }
    }
    func rebuild() {
        guard let o = try? master.project.object(.form, c.subformName) else { model = nil; return }
        let sf = FormDef.from(json: o.definition)
        guard let td = try? TableData(project: master.project, table: sf.recordSource) else { model = nil; return }
        let mv = master.current(c.linkMaster)
        let k = "\(sf.recordSource)|\(mv)"; if k == key, model != nil { return }; key = k
        if !c.linkChild.isEmpty { td.filter = master.isNew || mv.isEmpty ? "0" : "\(quoteIdent(c.linkChild)) = \(Double(mv) != nil ? mv : quoteLiteral(mv))" }
        model = TableGridModel(td: td); version += 1
    }
}

struct FormDocView: View {
    @EnvironmentObject var app: AppState
    let name: String; let controller: DocController; let design: Bool
    @State private var def = FormDef()
    @State private var rt: FormRuntime?
    @State private var sel: Set<UUID> = []
    @State private var painter: ControlStyle? = nil
    @State private var loaded = false
    @State private var layoutMode = false
    @State private var showProps = true
    @State private var showFields = true
    @State private var showTabOrder = false
    @State private var showCondFmt = false

    var body: some View {
        Group {
            if let rt = rt { if design { designer(rt) } else { runtime(rt) } } else { Color.white }
        }.onAppear { load() }.undoTracking($def, controller)
    }

    func load() {
        guard !loaded, let p = app.project else { return }; loaded = true
        if let o = try? p.object(.form, name) { def = FormDef.from(json: o.definition) }
        if let v = ProcessInfo.processInfo.environment["ACCESSMAC_FORMVIEW"], !design { def.defaultView = v }      // automation: force a default view
        let r = FormRuntime(project: p, name: name, def: def, app: app); r.onError = { app.showError($0) }; rt = r
        controller.save = { save() }
        controller.refresh = { r.reload() }
        controller.perform = { cmd in DispatchQueue.main.async { handle(cmd) } }
        if !design { r.runEvent("OnOpen"); r.runEvent("OnLoad"); r.startTimer() }
    }
    @State private var splitCache: TableGridModel?
    @State private var splitSeen = -1
    func splitModel(_ rt: FormRuntime, _ td: TableData) -> TableGridModel {
        if let m = splitCache { if splitSeen != rt.splitVersion { m.reload(); DispatchQueue.main.async { splitSeen = rt.splitVersion } }; return m }
        let m = TableGridModel(td: td); DispatchQueue.main.async { splitCache = m; splitSeen = rt.splitVersion }; return m
    }
    func save() { try? app.project?.saveObject(.form, name: name, definition: def.json()); rt?.def = def; app.statusText = "Form '\(name)' saved."; app.navVersion += 1 }

    // MARK: Form view
    func runtime(_ rt: FormRuntime) -> some View {
        VStack(spacing: 0) {
            switch rt.def.defaultView {
            case "Datasheet": if let td = rt.td { GridRepresentable(model: TableGridModel(td: td), version: 0) } else { Text("Datasheet requires a table record source.") }
            case "Split Form":
                // top: the form for the current record; bottom: a datasheet of all records — selecting a row moves the form to it
                ScrollView([.horizontal, .vertical]) {
                    let d = rt.def; let z = CGFloat(app.zoom); let g: CGFloat = d.recordSelectors ? 24 : 0; let hh: CGFloat = d.showHeader ? CGFloat(d.headerHeight) : 0
                    canvas(rt, live: true, showData: true).scaleEffect(z, anchor: .topLeading).frame(width: (CGFloat(d.width) + g) * z, height: (CGFloat(d.height) + hh) * z, alignment: .topLeading).padding(12)
                }.defaultScrollAnchor(.topLeading).background(Theme.docBg).frame(minHeight: 160, idealHeight: 280)
                Rectangle().fill(Theme.ribbonBorder).frame(height: 4)
                if let td = rt.td {
                    GridRepresentable(model: splitModel(rt, td), version: rt.splitVersion, onSelect: { r, _ in if r >= 0, r < rt.ids.count, r != rt.idx, !rt.isNew { rt.go(r) } }, onError: { app.showError($0) })
                        .frame(minHeight: 120)
                } else { Text("Split Form requires a table record source.").foregroundColor(.secondary).frame(maxWidth: .infinity, minHeight: 80) }
            case "Continuous Forms":
                ScrollView { LazyVStack(spacing: 0) { ForEach(Array(rt.ids.enumerated()), id: \.offset) { i, _ in
                    ContinuousRow(rt: rt, index: i).frame(height: contentHeight(rt.def)).overlay(alignment: .bottom) { Rectangle().fill(Theme.gridLine).frame(height: 1) } } } }.background(Color.white)
            default:
                ScrollView([.horizontal, .vertical]) {
                    let d = rt.def; let z = CGFloat(app.zoom); let g: CGFloat = d.recordSelectors ? 24 : 0; let hh: CGFloat = d.showHeader ? CGFloat(d.headerHeight) : 0
                    canvas(rt, live: true, showData: true).scaleEffect(z, anchor: .topLeading).frame(width: (CGFloat(d.width) + g) * z, height: (CGFloat(d.height) + hh) * z, alignment: .topLeading).padding(20).frame(maxWidth: .infinity, alignment: .topLeading)
                }.defaultScrollAnchor(.topLeading).background(Theme.docBg)
            }
            recordNavigator(rt)
        }
        .onKeyPress(.pageDown) { rt.go(rt.idx + 1); return .handled }
        .onKeyPress(.pageUp) { rt.go(rt.idx - 1); return .handled }
        .onDisappear { _ = rt.saveRecord(); rt.stopTimer(); rt.runEvent("OnClose") }
    }
    func contentHeight(_ d: FormDef) -> CGFloat { (d.controls.map { $0.y + $0.h }.max() ?? 40) + 8 }

    static let selOrange = Color(hex: 0xF59E36)

    func headerBand(_ d: FormDef, width: CGFloat) -> some View {
        HStack(spacing: 14) {
            AccessIcon(name: "rectangle.and.pencil.and.ellipsis", size: 16, color: Theme.accent).frame(width: 40, height: 26)
                .background(RoundedRectangle(cornerRadius: 2).fill(Color.white.opacity(0.75))).overlay(RoundedRectangle(cornerRadius: 2).stroke(Color(white: 0.8), lineWidth: 1))
            Text(d.title.isEmpty ? "Form" : d.title).font(.system(size: 22, weight: .light)).foregroundColor(Color(hexString: d.titleColor)).lineLimit(1)
            Spacer()
        }.padding(.leading, 48).frame(width: width, height: CGFloat(d.headerHeight)).background(Color(hexString: d.bandColor))
    }

    /// Single-form canvas as seen in Form View / Layout View: header band, record selector gutter, controls.
    func canvas(_ rt: FormRuntime, live: Bool, showData: Bool) -> some View {
        let d = rt.def; let gutter: CGFloat = d.recordSelectors ? 24 : 0; let hh: CGFloat = d.showHeader ? CGFloat(d.headerHeight) : 0
        return ZStack(alignment: .topLeading) {
            Color(hexString: d.backColor)
            if d.showHeader && ProcessInfo.processInfo.environment["NOHDR"] == nil { headerBand(d, width: CGFloat(d.width) + gutter) }
            if d.recordSelectors && ProcessInfo.processInfo.environment["NOSEL"] == nil { AccessIcon(name: "arrowtriangle.right.fill", size: 10, color: .black).offset(x: 9, y: hh + 16) }
            ForEach(rt.def.controls) { c in ControlView(c: c, rt: rt, live: live, showData: showData, master: rt).offset(x: c.x + gutter, y: c.y + hh) }
        }.frame(width: CGFloat(d.width) + gutter, height: CGFloat(d.height) + hh, alignment: .topLeading).clipped().overlay(Rectangle().stroke(Color(white: 0.85), lineWidth: 1))
    }
    func visibleControls(_ rt: FormRuntime) -> [ControlDef] {
        rt.def.controls.filter { c in
            guard !c.page.isEmpty else { return true }
            guard let tab = rt.def.controls.first(where: { $0.type == .tab }) else { return true }
            let pages = tab.options.split(separator: ";").map(String.init); return c.page == (rt.tabPage[tab.id] ?? pages.first ?? "")
        }
    }

    func recordNavigator(_ rt: FormRuntime) -> some View {
        func nb(_ i: String, _ a: @escaping () -> Void) -> some View { Button(action: a) { Image(systemName: i).font(.system(size: 9)).foregroundColor(Color(white: 0.3)).frame(width: 20, height: 18) }.buttonStyle(.plain) }
        return HStack(spacing: 5) {
            Text("Record:").font(.system(size: 12)).foregroundColor(Theme.text)
            nb("backward.end.fill") { rt.go(0) }; nb("arrowtriangle.left.fill") { rt.go(rt.idx - 1) }
            Text("\(rt.position) of \(rt.count)").font(.system(size: 12)).frame(minWidth: 62, minHeight: 19).background(Color.white).overlay(Rectangle().stroke(Color(white: 0.7), lineWidth: 1))
            nb("arrowtriangle.right.fill") { rt.go(rt.idx + 1) }; nb("forward.end.fill") { rt.go(rt.ids.count - 1) }
            nb("arrowtriangle.right.fill") { rt.newRecord() }.overlay(Text("✱").font(.system(size: 8)).offset(x: 7, y: -5)).help("New (blank) record")
            if rt.isNew { Button("Save Record") { rt.saveRecord() }.controlSize(.small) }
            HStack(spacing: 4) { AccessIcon(name: "line.3.horizontal.decrease.circle", size: 14).foregroundColor(rt.filter.isEmpty ? Theme.textDisabled : Theme.accent)
                Text(rt.filter.isEmpty ? "No Filter" : "Filtered").font(.system(size: 12)).foregroundColor(rt.filter.isEmpty ? Theme.textDisabled : Theme.text) }
                .padding(.horizontal, 6).frame(height: 19).background(Color.white).overlay(Rectangle().stroke(Color(white: 0.7), lineWidth: 1)).onTapGesture { if !rt.filter.isEmpty { rt.applyFilter("") } }
            Button { app.confirm(unless: AppOptions.confirmRecordDeletions, "Delete Record", "You are about to delete 1 record(s). If you click Yes, you won't be able to undo this Delete operation. Are you sure you want to delete these records?", ok: "Yes") { rt.deleteRecord() } } label: { AccessIcon(name: "xmark", size: 12).foregroundColor(Color(white: 0.3)).frame(width: 20, height: 18) }.buttonStyle(.plain).help("Delete record")
            Spacer()
        }.padding(.horizontal, 8).frame(height: 26).background(Theme.recordBar)
    }

    // MARK: Design / Layout
    func sectionBar(_ name: String, width: CGFloat) -> some View {
        HStack(spacing: 5) { AccessIcon(name: "arrowtriangle.right.fill", size: 9); Text(name).font(.system(size: 11)) }
            .foregroundColor(Theme.text).padding(.leading, 6).frame(width: width, height: 18, alignment: .leading).background(Color(hex: 0xE4E4E4))
            .overlay(alignment: .bottom) { Rectangle().fill(Color(white: 0.7)).frame(height: 1) }
    }
    func ruler(horizontal: Bool, length: CGFloat) -> some View { DesignRuler(horizontal: horizontal, length: length) }

    // MARK: Design / Layout
    func designer(_ rt: FormRuntime) -> some View {
        HStack(spacing: 0) {
            ScrollView([.horizontal, .vertical]) {
                let w = CGFloat(def.width), hh = def.showHeader ? CGFloat(def.headerHeight) : 0
                let gutter: CGFloat = layoutMode && def.recordSelectors ? 24 : 0
                VStack(alignment: .leading, spacing: 0) {
                    if !layoutMode { HStack(spacing: 0) { Color(hex: 0xF0F0F0).frame(width: 16, height: 16); ruler(horizontal: true, length: w + 80) } }
                    HStack(alignment: .top, spacing: 0) {
                        if !layoutMode { ruler(horizontal: false, length: (def.height + Double(hh)) + 120) }
                        VStack(alignment: .leading, spacing: 0) {
                            if def.showHeader {
                                if !layoutMode { sectionBar("Form Header", width: w) }
                                headerBand(def, width: w + gutter).onTapGesture { sel = [] }
                            }
                            if !layoutMode { sectionBar("Detail", width: w) }
                            ZStack(alignment: .topLeading) {
                                Color(hexString: def.backColor).frame(width: w + gutter, height: CGFloat(def.height))
                                    .overlay(layoutMode ? nil : GridDots().opacity(0.3))
                                    .contentShape(Rectangle()).onTapGesture { sel = [] }
                                    .onDrop(of: [.plainText], isTargeted: nil) { prov in
                                        _ = prov.first?.loadObject(ofClass: NSString.self) { s, _ in
                                            guard let f = s as? String, f.hasPrefix("field:") else { return }
                                            DispatchQueue.main.async { addBound(String(f.dropFirst(6))) } }
                                        return true }
                                ForEach($def.controls) { $c in
                                    let id = c.id
                                    ControlView(c: c, rt: rt, live: false, showData: layoutMode, master: rt)
                                        .overlay(sel.contains(id) ? Rectangle().stroke(Self.selOrange, lineWidth: 2) : nil)
                                        .overlay(alignment: .bottomTrailing) { if sel.contains(id) { Rectangle().fill(Self.selOrange).frame(width: 7, height: 7).gesture(DragGesture().onChanged { v in c.w = max(20, snap(c.w + v.translation.width - 0)); c.h = max(14, snap(c.h + v.translation.height)) }.onEnded { _ in rt.def = def }) } }
                                        .offset(x: c.x + gutter, y: c.y)
                                        .gesture(DragGesture(minimumDistance: 2).onChanged { v in
                                            if !sel.contains(id) { sel = NSEvent.modifierFlags.contains(.shift) ? sel.union([id]) : [id] }
                                            if dragOrigin.isEmpty { for k in def.controls where sel.contains(k.id) { dragOrigin[k.id] = CGPoint(x: k.x, y: k.y) } }
                                            for i in def.controls.indices where sel.contains(def.controls[i].id) { if let o = dragOrigin[def.controls[i].id] { def.controls[i].x = max(0, snap(o.x + v.translation.width)); def.controls[i].y = max(0, snap(o.y + v.translation.height)) } }
                                        }.onEnded { _ in dragOrigin = [:]; rt.def = def })
                                        .onTapGesture { sel = NSEvent.modifierFlags.contains(.shift) ? (sel.contains(id) ? sel.subtracting([id]) : sel.union([id])) : [id] }
                                }
                            }
                            .frame(width: w + gutter, height: CGFloat(def.height), alignment: .topLeading)
                        }
                        .overlay(Rectangle().stroke(Color(white: 0.8), lineWidth: 1))
                    }
                }.padding(layoutMode ? 20 : 0)
            }.background(layoutMode ? Theme.docBg : Color(hex: 0xE9EBEE))
            if showFields { fieldList.frame(width: 230) }
            if showProps { PropertySheet(def: $def, sel: sel, rt: rt, app: app).frame(width: 300) }
        }
        .sheet(isPresented: $showTabOrder) { TabOrderSheet(def: $def, isPresented: $showTabOrder) }
        .sheet(isPresented: $showCondFmt) { CondFormatSheet(def: $def, sel: sel, isPresented: $showCondFmt) }
    }
    @State private var dragOrigin: [UUID: CGPoint] = [:]
    func snap(_ v: CGFloat) -> CGFloat { (v / 4).rounded() * 4 }

    var fieldList: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack { Text("Field List").font(.system(size: 15)).foregroundColor(Theme.text); Spacer(); AccessIcon(name: "xmark", size: 14).onTapGesture { showFields = false } }.padding(.horizontal, 10).frame(height: 36)
            HStack(spacing: 6) { AccessIcon(name: "list.bullet.rectangle", size: 15, color: Theme.accent); Text("Show all tables").font(.system(size: 11)).foregroundColor(Color(hex: 0x0563C1)) }.padding(.horizontal, 10).padding(.bottom, 8)
            Text(def.recordSource.isEmpty ? "No fields available to be added to the current view." : "Fields available for this view:").font(.system(size: 11)).foregroundColor(Theme.groupLabel).padding(.horizontal, 10).padding(.bottom, 6)
            ScrollView { VStack(alignment: .leading, spacing: 0) { ForEach(rt?.fields ?? []) { f in
                Text(f.name).font(.system(size: 11)).foregroundColor(Theme.text).padding(.leading, 22).frame(maxWidth: .infinity, alignment: .leading).frame(height: 18).contentShape(Rectangle())
                    .onTapGesture(count: 2) { addBound(f.name) }.onDrag { NSItemProvider(object: "field:\(f.name)" as NSString) } } } }
            Spacer()
        }.background(Color.white).overlay(alignment: .leading) { Rectangle().fill(Theme.ribbonBorder).frame(width: 1) }
    }

    func addBound(_ field: String) {
        guard let f = rt?.fields.first(where: { $0.name == field }) else { return }
        let y = (def.controls.map { $0.y + $0.h }.max() ?? 0) + 8
        var type: ControlType = .textBox; if f.type == .boolean { type = .checkBox } else if f.type == .dateTime { type = .datePicker } else if f.type == .blob { type = .image }
        let lbl = ControlDef(type: .label, name: "lbl\(field)", x: 20, y: y, w: 130, h: 24, caption: field + ":")
        var c = ControlDef(type: type, name: "txt\(field)", x: 160, y: y, w: 200, h: 24, field: field); c.tabIndex = def.controls.count
        def.controls += [lbl, c]; sel = [c.id]; def.height = max(def.height, y + 50)
    }

    func handle(_ cmd: String) {
        switch cmd {
        case "view.layout": layoutMode = true
        case "view.design": layoutMode = false
        case let g where g.hasPrefix("goto:"):
            switch g.dropFirst(5) { case "First": rt?.go(0); case "Last": rt?.go((rt?.ids.count ?? 1) - 1); case "Next": rt?.go((rt?.idx ?? 0) + 1); case "Previous": rt?.go((rt?.idx ?? 0) - 1); case "New": rt?.newRecord(); default: break }
        case "form.title": def.showHeader.toggle(); if def.showHeader && def.title.isEmpty { def.title = name }
        case "form.datetime":
            var c = ControlDef(type: .calculated, name: "Date\(def.controls.count)", x: max(20, def.width - 200), y: 8, w: 170, h: 26, field: "=date('now')"); c.fontSize = 12; c.tabIndex = def.controls.count
            def.controls.append(c); sel = [c.id]
        case let f where f.hasPrefix("fmt.ctl."):
            func each(_ change: (inout ControlDef) -> Void) { for i in def.controls.indices where sel.contains(def.controls[i].id) { change(&def.controls[i]) } }
            let key = String(f.dropFirst(8))
            if key == "bold" { let on = !(def.controls.first { sel.contains($0.id) }?.bold ?? false); each { $0.bold = on } }
            else if key == "italic" { let on = !(def.controls.first { sel.contains($0.id) }?.italic ?? false); each { $0.italic = on } }
            else if key == "underline" { let on = !(def.controls.first { sel.contains($0.id) }?.underline ?? false); each { $0.underline = on } }
            else if key.hasPrefix("font:") { let v = String(key.dropFirst(5)); each { $0.fontName = v } }
            else if key.hasPrefix("nf:") { let v = String(key.dropFirst(3)); each { $0.format = v; $0.decimals = nil } }
            else if key == "dec+" || key == "dec-" {
                each { let base = $0.decimals ?? NumberFormat.defaultDecimals($0.format); $0.decimals = max(0, min(10, base + (key == "dec+" ? 1 : -1))); if $0.format.isEmpty { $0.format = "Fixed" } }
            }
            else if key == "painter" {
                if let st = painter { each { st.apply(to: &$0) }; painter = nil; app.statusText = "Formatting applied." }
                else if sel.count == 1, let c = def.controls.first(where: { sel.contains($0.id) }) { painter = ControlStyle(c); app.statusText = "Format Painter: click the controls to format, then choose Format Painter again." }
                else { app.info("Select the control whose formatting you want to copy.") }
                return
            }
            else if key == "selectall" { sel = Set(def.controls.map(\.id)) }
            else if key.hasPrefix("size:") { let n = Double(key.dropFirst(5)) ?? 12; each { $0.fontSize = n } }
            else if key.hasPrefix("fore:") { let v = String(key.dropFirst(5)); each { $0.foreColor = v } }
            else if key.hasPrefix("back:") { let v = String(key.dropFirst(5)); each { $0.backColor = v } }
            else if key.hasPrefix("border:") { let v = String(key.dropFirst(7)); each { $0.borderColor = v } }
            else if key == "alignl" { each { $0.textAlign = "left" } } else if key == "alignc" { each { $0.textAlign = "center" } } else if key == "alignr" { each { $0.textAlign = "right" } }
            if sel.isEmpty && key != "selectall" { app.info("Select one or more controls first.") }
        case "form.fieldlist": showFields.toggle()
        case "form.props": showProps.toggle()
        case "form.taborder": showTabOrder = true
        case let t where t.hasPrefix("theme:"): if let th = DesignTheme.named(String(t.dropFirst(6))) { def.apply(theme: th) }
        case "form.condfmt": if sel.isEmpty { app.info("Select a control first.") } else { showCondFmt = true }
        case "ctl.delete": def.controls.removeAll { sel.contains($0.id) }; sel = []
        case let s where s.hasPrefix("ctl.add:"):
            guard let t = ControlType(rawValue: String(s.dropFirst(8))) else { return }
            let n = def.controls.filter { $0.type == t }.count + 1
            var c = ControlDef(type: t, name: "\(t.rawValue.replacingOccurrences(of: " ", with: ""))\(n)", x: 40 + CGFloat(def.controls.count % 6) * 12, y: 40 + CGFloat(def.controls.count % 6) * 12, w: 160, h: 24)
            switch t { case .label: c.caption = "Label\(n)"; case .button: c.caption = "Button\(n)"; c.w = 100; c.h = 28; case .subform, .list, .tab: c.w = 320; c.h = 140; if t == .tab { c.options = "Page1;Page2" }
            case .optionGroup: c.options = "Option1;Option2"; c.h = 70; case .image: c.w = 100; c.h = 100; case .navigation: c.w = 200; c.h = 30; case .comboBox: c.rowSource = ""; default: break }
            c.tabIndex = def.controls.count; def.controls.append(c); sel = [c.id]
        case let s where s.hasPrefix("align.") || s.hasPrefix("size.") || s.hasPrefix("order."):
            let items = def.controls.filter { sel.contains($0.id) }; guard let first = items.first else { return }
            func each(_ f: (inout ControlDef) -> Void) { for i in def.controls.indices where sel.contains(def.controls[i].id) { f(&def.controls[i]) } }
            switch s {
            case "align.left": each { $0.x = first.x }; case "align.right": each { $0.x = first.x + first.w - $0.w }; case "align.top": each { $0.y = first.y }; case "align.bottom": each { $0.y = first.y + first.h - $0.h }
            case "align.hcenter": each { $0.x = first.x + (first.w - $0.w) / 2 }; case "align.vcenter": each { $0.y = first.y + (first.h - $0.h) / 2 }
            case "size.width": each { $0.w = first.w }; case "size.height": each { $0.h = first.h }
            case "size.grid": each { $0.x = (($0.x) / 8).rounded() * 8; $0.y = (($0.y) / 8).rounded() * 8; $0.w = max(16, (($0.w) / 8).rounded() * 8); $0.h = max(16, (($0.h) / 8).rounded() * 8) }
            case "order.front": let m = def.controls.filter { sel.contains($0.id) }; def.controls.removeAll { sel.contains($0.id) }; def.controls += m
            case "order.back": let m = def.controls.filter { sel.contains($0.id) }; def.controls.removeAll { sel.contains($0.id) }; def.controls = m + def.controls
            default: break }
        default: break
        }
        rt?.def = def
    }
}

struct ContinuousRow: View {
    @ObservedObject var rt: FormRuntime; let index: Int
    var body: some View {
        // Each row temporarily binds the shared runtime to its record on tap; display uses a lightweight per-record snapshot.
        let id = rt.ids[index]
        let snap = (try? rt.project.db.query("SELECT * FROM \(quoteIdent(rt.def.recordSource)) WHERE rowid=?", [.int(id)]))
        ZStack(alignment: .topLeading) {
            Color(hexString: rt.def.backColor)
            ForEach(rt.def.controls.filter { $0.type != .subform }) { c in
                let v = snap.flatMap { s in s.columns.firstIndex(of: c.field).map { s.rows[0][$0].description } } ?? ""
                Group {
                    if c.type == .label { Text(c.caption).font(.system(size: c.fontSize)) } else if c.type == .button { Button(c.caption) { rt.go(index); rt.perform(c.onClick) }.buttonStyle(.bordered) }
                    else { Text(v).font(.system(size: c.fontSize)).padding(.horizontal, 3).frame(width: c.w, height: c.h, alignment: .leading).border(Color(hexString: c.borderColor)) }
                }.offset(x: c.x, y: c.y)
            }
        }.contentShape(Rectangle()).onTapGesture { rt.go(index) }.background(rt.idx == index ? Theme.selectionBlue.opacity(0.3) : Color.clear)
    }
}

struct GridDots: View {
    var body: some View { Canvas { ctx, size in
        var x: CGFloat = 0; while x < size.width { var y: CGFloat = 0; while y < size.height { ctx.fill(Path(CGRect(x: x, y: y, width: 1, height: 1)), with: .color(.gray)); y += 16 }; x += 16 } } }
}

struct TabOrderSheet: View {
    @Binding var def: FormDef; @Binding var isPresented: Bool
    var body: some View {
        VStack(alignment: .leading) {
            Text("Tab Order").font(.headline)
            List {
                ForEach(def.controls.indices.sorted { def.controls[$0].tabIndex < def.controls[$1].tabIndex }.filter { ![.label].contains(def.controls[$0].type) }, id: \.self) { i in
                    HStack { Text(def.controls[i].name); Spacer(); Text("\(def.controls[i].tabIndex)").foregroundColor(.secondary)
                        Button { shift(i, -1) } label: { Image(systemName: "arrow.up") }; Button { shift(i, 1) } label: { Image(systemName: "arrow.down") } }
                }
            }.frame(width: 380, height: 280)
            HStack { Spacer(); Button("Done") { isPresented = false }.keyboardShortcut(.defaultAction) }
        }.padding(14)
    }
    func shift(_ i: Int, _ d: Int) {
        let order = def.controls.indices.sorted { def.controls[$0].tabIndex < def.controls[$1].tabIndex }
        guard let p = order.firstIndex(of: i), order.indices.contains(p + d) else { return }
        let j = order[p + d]; let t = def.controls[i].tabIndex; def.controls[i].tabIndex = def.controls[j].tabIndex; def.controls[j].tabIndex = t
    }
}

struct PropertySheet: View {
    @Binding var def: FormDef; let sel: Set<UUID>; let rt: FormRuntime; let app: AppState
    var idx: Int? { sel.count == 1 ? def.controls.firstIndex { $0.id == sel.first } : nil }
    var macros: [String] { ((try? app.project?.objects(.macro)) ?? []).map(\.name) }
    var scripts: [String] { ((try? app.project?.objects(.module)) ?? []).map(\.name) }
    var forms: [String] { ((try? app.project?.objects(.form)) ?? []).map(\.name) }
    var tables: [String] { ((try? app.project?.tableNames()) ?? []) + (((try? app.project?.objects(.query)) ?? []).map(\.name)) }

    @State private var tab = "All"
    static let cats: [String: String] = [
        "Caption": "Format", "Left": "Format", "Top": "Format", "Width": "Format", "Height": "Format", "Font Size": "Format", "Bold": "Format", "Fore Color": "Format", "Back Color": "Format",
        "Border Color": "Format", "Visible": "Format", "Title": "Format", "Default View": "Format",
        "Control Source": "Data", "Row Source": "Data", "Options": "Data", "Validation Rule": "Data", "Validation Text": "Data", "Enabled": "Data", "Record Source": "Data",
        "Filter": "Data", "Order By": "Data", "Allow Edits": "Data", "Allow Additions": "Data", "Allow Deletions": "Data",
        "On Click": "Event", "OnOpen": "Event", "OnLoad": "Event", "OnClose": "Event", "BeforeUpdate": "Event", "AfterUpdate": "Event", "OnChange": "Event", "OnCurrent": "Event", "BeforeInsert": "Event", "AfterInsert": "Event", "OnDelete": "Event", "AfterDelete": "Event"]
    var selectionType: String { idx.map { def.controls[$0].type.rawValue } ?? (sel.count > 1 ? "Multiple selection" : "Form") }
    var selectionName: String { idx.map { def.controls[$0].name } ?? (sel.count > 1 ? "\(sel.count) controls" : "Form") }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack { Text("Property Sheet").font(.system(size: 15)).foregroundColor(Theme.text); Spacer(); AccessIcon(name: "xmark", size: 14) }.padding(.horizontal, 10).frame(height: 36)
            HStack(spacing: 4) { Text("Selection type:").font(.system(size: 11)).foregroundColor(Theme.groupLabel); Text(selectionType).font(.system(size: 11, weight: .semibold)).foregroundColor(Theme.text) }.padding(.horizontal, 10).padding(.bottom, 4)
            Text(selectionName).font(.system(size: 12)).foregroundColor(Theme.text).padding(.horizontal, 6).frame(maxWidth: .infinity, alignment: .leading).frame(height: 24).background(Color.white).overlay(Rectangle().stroke(Color(white: 0.7), lineWidth: 1)).padding(.horizontal, 8)
            HStack(spacing: 0) {
                ForEach(["Format", "Data", "Event", "Other", "All"], id: \.self) { t in
                    Text(t).font(.system(size: 12)).foregroundColor(Theme.text).padding(.horizontal, 10).frame(height: 28)
                        .overlay(alignment: .bottom) { if tab == t { Rectangle().fill(Theme.accent).frame(height: 2) } }.contentShape(Rectangle()).onTapGesture { tab = t }
                }
            }.padding(.horizontal, 6).padding(.top, 6)
            Rectangle().fill(Color(white: 0.8)).frame(height: 1)
            ScrollView { VStack(spacing: 0) { if let i = idx { controlProps(i) } else if sel.isEmpty { formProps } }.padding(.horizontal, 8).padding(.top, 6) }
        }.background(Color.white).overlay(alignment: .leading) { Rectangle().fill(Theme.ribbonBorder).frame(width: 1) }
    }

    func row<C: View>(_ l: String, @ViewBuilder _ c: () -> C) -> some View {
        let cat = Self.cats[l] ?? "Other"
        return Group {
            if tab == "All" || tab == cat {
                HStack(spacing: 0) {
                    Text(l).font(.system(size: 11)).foregroundColor(Theme.text).padding(.horizontal, 5).frame(width: 122, height: 22, alignment: .leading).background(Theme.navBg).overlay(Rectangle().stroke(Color(white: 0.75), lineWidth: 0.5))
                    c().font(.system(size: 11)).padding(.horizontal, 3).frame(maxWidth: .infinity, minHeight: 22, alignment: .leading).background(Color.white).overlay(Rectangle().stroke(Color(white: 0.75), lineWidth: 0.5))
                }
            }
        }
    }
    func tf(_ b: Binding<String>) -> some View { TextField("", text: b).textFieldStyle(.plain) }
    func num(_ b: Binding<Double>) -> some View { TextField("", value: b, formatter: { let f = NumberFormatter(); f.maximumFractionDigits = 1; return f }()).textFieldStyle(.plain) }
    func actionPicker(_ b: Binding<String>) -> some View {
        var opts: [(String, String)] = [("(none)", "")]
        opts += macros.map { ("Macro: \($0)", "macro:\($0)") } + scripts.map { ("Script: \($0)", "script:\($0)") }
        opts += ["Save", "New", "Delete", "Next", "Prev", "Close"].map { ("Record: \($0)", "action:\($0)") }
        return AccessPicker(selection: b, options: opts)
    }

    @ViewBuilder func controlProps(_ i: Int) -> some View {
        let c = $def.controls[i]; let t = def.controls[i].type
        row("Name") { tf(c.name) }
        if [.label, .button, .optionGroup, .image].contains(t) { row("Caption") { tf(c.caption) } }
        if [.textBox, .checkBox, .comboBox, .list, .optionGroup, .datePicker, .image, .calculated].contains(t) {
            row("Control Source") { HStack { AccessPicker(selection: c.field, options: [("(unbound)", "")] + rt.fields.map { ($0.name, $0.name) }); if t == .calculated || t == .textBox { TextField("=expr", text: c.field).textFieldStyle(.roundedBorder).frame(width: 60) } } } }
        if t == .comboBox || t == .list { row("Row Source") { tf(c.rowSource) }; Text("Use  Table.Field  or  a;b;c").font(.system(size: 9)).foregroundColor(.secondary) }
        if t == .optionGroup || t == .tab { row(t == .tab ? "Pages" : "Options") { tf(c.options) } }
        if t == .subform { row("Source Object") { AccessPicker(selection: c.subformName, options: [("(none)", "")] + forms.map { ($0, $0) }) }
            row("Link Child Fields") { tf(c.linkChild) }; row("Link Master Fields") { tf(c.linkMaster) } }
        if t == .button { row("On Click") { actionPicker(c.onClick) } }
        if t != .label && t != .button { row("After Update") { actionPicker(Binding(get: { c.wrappedValue.events["AfterUpdate"] ?? "" }, set: { c.wrappedValue.events["AfterUpdate"] = $0.isEmpty ? nil : $0 })) } }
        if t != .label { row("Locked") { Toggle("", isOn: c.locked).labelsHidden() } }
        if t != .label && t != .button && t != .subform { row("Default Value") { TextField("", text: c.defaultValue).textFieldStyle(.plain) } }
        row("ControlTip Text") { TextField("", text: c.controlTip).textFieldStyle(.plain) }
        row("On Dbl Click") { actionPicker(Binding(get: { c.wrappedValue.events["OnDblClick"] ?? "" }, set: { c.wrappedValue.events["OnDblClick"] = $0.isEmpty ? nil : $0 })) }
        if t != .tab { row("Tab Page") { tf(c.page) } }
        Divider()
        row("Left") { num(c.x) }; row("Top") { num(c.y) }; row("Width") { num(c.w) }; row("Height") { num(c.h) }
        row("Font Size") { num(c.fontSize) }; row("Bold") { Toggle("", isOn: c.bold).labelsHidden() }; row("Italic") { Toggle("", isOn: c.italic).labelsHidden() }; row("Format") { AccessPicker(selection: c.format, options: [("(none)", "")] + NumberFormat.names.map { ($0, $0) }) }; row("Underline") { Toggle("", isOn: c.underline).labelsHidden() }
        row("Fore Color") { ColorPicker("", selection: Binding(get: { Color(hexString: c.wrappedValue.foreColor) }, set: { c.wrappedValue.foreColor = $0.hexString() })).labelsHidden() }
        row("Back Color") { ColorPicker("", selection: Binding(get: { Color(hexString: c.wrappedValue.backColor) }, set: { c.wrappedValue.backColor = $0.hexString() })).labelsHidden() }
        row("Border Color") { ColorPicker("", selection: Binding(get: { Color(hexString: c.wrappedValue.borderColor) }, set: { c.wrappedValue.borderColor = $0.hexString() })).labelsHidden() }
        if [.textBox, .comboBox, .datePicker].contains(t) { row("Validation Rule") { tf(c.validationRule) }; row("Validation Text") { tf(c.validationText) } }
        row("Enabled") { Toggle("", isOn: c.enabled).labelsHidden() }; row("Visible") { Toggle("", isOn: c.visible).labelsHidden() }
        row("Tab Index") { TextField("", value: c.tabIndex, formatter: NumberFormatter()).textFieldStyle(.roundedBorder) }
    }

    @ViewBuilder var formProps: some View {
        row("Record Source") { AccessPicker(selection: $def.recordSource, options: [("(none)", "")] + tables.map { ($0, $0) }) }
            .onChange(of: def.recordSource) { _ in rt.def = def; rt.bindSource() }
        row("Title") { tf($def.title) }
        row("Default View") { AccessPicker(selection: $def.defaultView, options: ["Single Form", "Continuous Forms", "Datasheet", "Split Form"].map { ($0, $0) }) }
        row("Filter") { tf($def.filter) }; row("Order By") { tf($def.orderBy) }
        row("Timer Interval (ms)") { TextField("0", value: $def.timerInterval, formatter: NumberFormatter()).textFieldStyle(.plain) }
        row("Width") { num($def.width) }; row("Height") { num($def.height) }
        row("Back Color") { ColorPicker("", selection: Binding(get: { Color(hexString: def.backColor) }, set: { def.backColor = $0.hexString() })).labelsHidden() }
        row("Data Entry") { Toggle("", isOn: $def.dataEntry).labelsHidden() }
        row("Allow Edits") { Toggle("", isOn: $def.allowEdits).labelsHidden() }; row("Allow Additions") { Toggle("", isOn: $def.allowAdditions).labelsHidden() }; row("Allow Deletions") { Toggle("", isOn: $def.allowDeletions).labelsHidden() }
        Divider(); Text("Event Procedures").font(.system(size: 10.5, weight: .semibold)).frame(maxWidth: .infinity, alignment: .leading)
        ForEach(["OnOpen", "OnLoad", "OnClose", "OnCurrent", "BeforeInsert", "AfterInsert", "BeforeUpdate", "AfterUpdate", "OnChange", "OnDelete", "AfterDelete", "OnTimer"], id: \.self) { ev in row(ev) { actionPicker(Binding(get: { def.events[ev] ?? "" }, set: { def.events[ev] = $0 })) } }
    }
}


/// Horizontal / vertical ruler used by the Form and Report design views.
struct DesignRuler: View {
    let horizontal: Bool; let length: CGFloat
    var body: some View {
        Canvas { ctx, size in
            ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color(hex: 0xF0F0F0)))
            var x: CGFloat = 0; var n = 0
            while x < length {
                let major = n % 6 == 0
                var p = Path()
                if horizontal { p.move(to: CGPoint(x: x, y: size.height)); p.addLine(to: CGPoint(x: x, y: size.height - (major ? 9 : 4))) }
                else { p.move(to: CGPoint(x: size.width, y: x)); p.addLine(to: CGPoint(x: size.width - (major ? 9 : 4), y: x)) }
                ctx.stroke(p, with: .color(Color(white: 0.45)), lineWidth: 0.7)
                if major && n > 0 { let t = Text("\(n / 6)").font(.system(size: 8)).foregroundColor(Color(white: 0.35)); ctx.draw(t, at: horizontal ? CGPoint(x: x + 6, y: 6) : CGPoint(x: 6, y: x + 6)) }
                x += 16; n += 1
            }
        }.frame(width: horizontal ? length : 16, height: horizontal ? 16 : length)
    }
}


/// Format ▸ Conditional Formatting for the selected controls (rules are applied in order; first true rule wins).
struct CondFormatSheet: View {
    @Binding var def: FormDef; let sel: Set<UUID>; @Binding var isPresented: Bool
    @State private var rules: [ControlRule] = []
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Conditional Formatting Rules").font(.headline)
            Text("Expression is an Access expression evaluated for the current record, e.g. [UnitPrice] > 50  or  IsNull([Email]).").font(.caption).foregroundColor(.secondary)
            ScrollView { VStack(spacing: 6) {
                ForEach($rules) { $r in
                    HStack(spacing: 6) {
                        TextField("Expression", text: $r.expression).textFieldStyle(.roundedBorder).frame(width: 220)
                        ColorPicker("Text", selection: Binding(get: { Color(hexString: r.foreColor) }, set: { r.foreColor = $0.hexString() })).labelsHidden()
                        Toggle("Fill", isOn: Binding(get: { !r.backColor.isEmpty }, set: { r.backColor = $0 ? "#FFF2CC" : "" })).toggleStyle(.checkbox)
                        if !r.backColor.isEmpty { ColorPicker("Fill", selection: Binding(get: { Color(hexString: r.backColor) }, set: { r.backColor = $0.hexString() })).labelsHidden() }
                        Toggle("Bold", isOn: $r.bold).toggleStyle(.checkbox)
                        Button { rules.removeAll { $0.id == r.id } } label: { Image(systemName: "xmark.circle") }.buttonStyle(.plain)
                    }
                }
            } }.frame(width: 560, height: 200)
            HStack { Button("Add Rule") { rules.append(ControlRule()) }; Spacer(); Button("Cancel") { isPresented = false }
                Button("OK") { for i in def.controls.indices where sel.contains(def.controls[i].id) { def.controls[i].rules = rules.filter { !$0.expression.trimmingCharacters(in: .whitespaces).isEmpty } }; isPresented = false }.keyboardShortcut(.defaultAction) }
        }.padding(14).onAppear { rules = def.controls.first { sel.contains($0.id) }?.rules ?? [] }
    }
}
