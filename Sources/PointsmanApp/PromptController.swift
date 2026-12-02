import AppKit
import SwiftUI
import PointsmanCore

/// What the user did in the picker.
enum PickerResult {
    case open(Destination, OpenOptions, alwaysForDomain: Bool)
    case copy
    case cancel
}

@MainActor final class PickerModel: ObservableObject {
    let urls: [URL]
    let source: String?
    @Published var choices: [Choice]
    @Published var selected: Int = 0
    @Published var optionHeld = false
    @Published var controlHeld = false
    var finish: (PickerResult) -> Void = { _ in }
    var share: () -> Void = {}

    init(urls: [URL], source: String?, choices: [Choice]) {
        self.urls = urls; self.source = source; self.choices = choices
    }

    var url: URL { urls[0] }
    var domain: String { RuleFactory.domain(of: url) ?? url.absoluteString }

    func keyLabel(_ i: Int) -> String? {
        if let k = choices[i].key, !k.isEmpty { return k.uppercased() }
        return i < 9 ? "\(i + 1)" : nil
    }

    func choose(_ i: Int, always: Bool = false, newWindow: Bool = false) {
        guard choices.indices.contains(i) else { return }
        finish(.open(choices[i].destination, OpenOptions(background: controlHeld, newWindow: newWindow), alwaysForDomain: always))
    }
}

// MARK: - View

struct PickerView: View {
    @ObservedObject var model: PickerModel
    private let columns = [GridItem(.adaptive(minimum: 92, maximum: 92), spacing: 6)]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            LazyVGrid(columns: columns, alignment: .leading, spacing: 6) {
                ForEach(Array(model.choices.enumerated()), id: \.element.id) { i, c in
                    Tile(choice: c, keyLabel: model.keyLabel(i), selected: i == model.selected)
                        .onHover { if $0 { model.selected = i } }
                        .onTapGesture {
                            let flags = NSEvent.modifierFlags
                            model.controlHeld = flags.contains(.control)
                            model.choose(i, always: flags.contains(.command))
                        }
                        .contextMenu { contextMenu(i, c) }
                }
            }
            footer
        }
        .padding(16)
        // Never narrower than the footer hints need (they must not wrap), never wider than 5 tiles.
        .frame(width: max(480, min(CGFloat(model.choices.count), 5) * 98 + 26))
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(.white.opacity(0.12)))
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                Image(systemName: "link").foregroundStyle(.secondary).font(.system(size: 12, weight: .semibold))
                Text(model.domain).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                if model.urls.count > 1 {
                    Text("+\(model.urls.count - 1) more").font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                if let s = model.source, let u = Installed.appURL(s) {
                    HStack(spacing: 4) {
                        Image(nsImage: NSWorkspace.shared.icon(forFile: u.path)).resizable().frame(width: 14, height: 14)
                        Text("from \(Installed.appName(s))").font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            Text(model.url.absoluteString)
                .font(.system(size: 11)).foregroundStyle(.secondary)
                .lineLimit(1).truncationMode(.middle)
        }
    }

    @ViewBuilder private var footer: some View {
        if model.optionHeld {
            HStack(spacing: 8) {
                Button { model.finish(.copy) } label: { Label("Copy Link", systemImage: "doc.on.doc") }
                Button { model.share() } label: { Label("Share…", systemImage: "square.and.arrow.up") }
                Spacer()
            }
            .controlSize(.small)
        } else {
            HStack(spacing: 12) {
                hint("↩", "Open")
                hint("⌘", "Always here")
                hint("⌃", "Background")
                hint("⇧", "Copy")
                hint("⌥", "More")
                Spacer()
                hint("esc", "")
            }
        }
    }

    private func hint(_ key: String, _ text: String) -> some View {
        HStack(spacing: 3) {
            Text(key).font(.system(size: 10, weight: .semibold, design: .rounded)).fixedSize()
                .padding(.horizontal, 4).padding(.vertical, 1)
                .background(.quaternary, in: RoundedRectangle(cornerRadius: 4))
            if !text.isEmpty { Text(text).font(.system(size: 10)).fixedSize() }
        }
        .foregroundStyle(.secondary)
    }

    @ViewBuilder private func contextMenu(_ i: Int, _ c: Choice) -> some View {
        Button("Open") { model.choose(i) }
        Button("Open in Background") { model.controlHeld = true; model.choose(i) }
        if let id = c.bundleID, Installed.isChromium(id) {
            Button("Open in New Window") { model.choose(i, newWindow: true) }
        }
        Divider()
        Button("Always Open \(model.domain) Here") { model.choose(i, always: true) }
        Divider()
        Button("Copy Link") { model.finish(.copy) }
    }
}

struct Tile: View {
    let choice: Choice
    let keyLabel: String?
    let selected: Bool

    var body: some View {
        VStack(spacing: 5) {
            ZStack(alignment: .bottomTrailing) {
                Image(nsImage: Catalog.icon(for: choice.destination)).resizable().interpolation(.high)
                    .frame(width: 46, height: 46)
                badge.offset(x: 4, y: 3)
            }
            .frame(width: 54, height: 50)
            Text(choice.title).font(.system(size: 11, weight: .medium)).lineLimit(1).truncationMode(.tail)
            Text(choice.subtitle ?? " ").font(.system(size: 9)).foregroundStyle(.secondary).lineLimit(1)
        }
        .padding(.vertical, 8).padding(.horizontal, 4)
        .frame(width: 92)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous)
            .fill(selected ? Color.accentColor.opacity(0.22) : Color.clear))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
            .strokeBorder(selected ? Color.accentColor.opacity(0.8) : .clear, lineWidth: 1.5))
        .overlay(alignment: .topLeading) {
            if let keyLabel {
                Text(keyLabel).font(.system(size: 9, weight: .bold, design: .rounded))
                    .frame(minWidth: 14, minHeight: 14)
                    .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 4))
                    .padding(5)
            }
        }
        .contentShape(Rectangle())
    }

    @ViewBuilder private var badge: some View {
        if choice.isPrivate {
            Image(systemName: "eye.slash.fill").font(.system(size: 9, weight: .bold)).foregroundStyle(.white)
                .frame(width: 20, height: 20).background(Circle().fill(Color(white: 0.15)))
                .overlay(Circle().strokeBorder(.white.opacity(0.9), lineWidth: 1.5))
        } else if choice.isProfile {
            Text(String(choice.title.prefix(1)).uppercased())
                .font(.system(size: 10, weight: .bold, design: .rounded)).foregroundStyle(.white)
                .frame(width: 20, height: 20)
                .background(Circle().fill(Color(nsColor: choice.color ?? .systemGray)))
                .overlay(Circle().strokeBorder(.white.opacity(0.9), lineWidth: 1.5))
        }
    }
}

// MARK: - Controller

/// Borderless panels refuse key status by default; the picker needs the keyboard.
final class KeyPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

@MainActor final class PromptController: NSObject, NSWindowDelegate {
    private let panel: KeyPanel
    private let model: PickerModel
    private var monitors: [Any] = []
    private var done = false
    private let completion: (PickerResult) -> Void

    init(urls: [URL], source: String?, choices: [Choice], completion: @escaping (PickerResult) -> Void) {
        self.completion = completion
        model = PickerModel(urls: urls, source: source, choices: choices)
        panel = KeyPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        super.init()
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .popUpMenu
        panel.isMovableByWindowBackground = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.delegate = self
        let host = NSHostingView(rootView: PickerView(model: model))
        panel.contentView = host
        panel.setContentSize(host.fittingSize)
        model.finish = { [weak self] r in self?.finish(r) }
        model.share = { [weak self] in self?.share() }
    }

    func show() {
        // Show on the screen with the mouse (not NSScreen.main, which can be the other display).
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main
        if let f = screen?.visibleFrame {
            let s = panel.frame.size
            panel.setFrameOrigin(NSPoint(x: f.midX - s.width / 2, y: f.midY - s.height / 2 + f.height * 0.1))
        }
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
        monitors.append(NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .flagsChanged]) { [weak self] e in
            guard let self else { return e }
            return self.handle(e) ? nil : e
        } as Any)
    }

    private func handle(_ e: NSEvent) -> Bool {
        let flags = e.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if e.type == .flagsChanged {
            model.optionHeld = flags.contains(.option)
            model.controlHeld = flags.contains(.control)
            // Shift alone copies the link (like ⌘C).
            if e.keyCode == 56 || e.keyCode == 60, flags == .shift { finish(.copy) }
            return false
        }
        let n = model.choices.count
        guard n > 0 else { if e.keyCode == 53 { finish(.cancel) }; return true }
        switch e.keyCode {
        case 53: finish(.cancel)                                         // esc
        case 36, 76, 49: model.choose(model.selected)                    // return, enter, space
        case 123, 126: model.selected = (model.selected - 1 + n) % n     // left, up
        case 124, 125: model.selected = (model.selected + 1) % n         // right, down
        case 48 where flags.contains(.control):                          // ⌃⇥ / ⌃⇧⇥
            model.selected = (model.selected + (flags.contains(.shift) ? n - 1 : 1)) % n
        default:
            guard let ch = e.charactersIgnoringModifiers?.lowercased(), !ch.isEmpty else { return false }
            if flags.contains(.command) {
                if ch == "c" { finish(.copy); return true }
                if ch == "w" { finish(.cancel); return true }
                return false
            }
            if let i = model.choices.firstIndex(where: { $0.key?.lowercased() == ch }) { model.choose(i); return true }
            if let d = Int(ch), d >= 1, d <= min(9, n) { model.choose(d - 1); return true }
            return false
        }
        return true
    }

    private func share() {
        guard let view = panel.contentView else { return }
        let picker = NSSharingServicePicker(items: model.urls)
        picker.show(relativeTo: NSRect(x: 20, y: 12, width: 1, height: 1), of: view, preferredEdge: .minY)
    }

    func windowDidResignKey(_ notification: Notification) {
        // Clicking elsewhere dismisses, unless a share sheet / context menu took focus briefly.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in
            guard let self, !self.done, !self.panel.isKeyWindow, NSApp.keyWindow == nil else { return }
            EventLog.write(["event": "picker-dismissed", "reason": "lost-focus", "frontmost": NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "-"])
            self.finish(.cancel)
        }
    }

    private func finish(_ r: PickerResult) {
        guard !done else { return }
        done = true
        monitors.forEach { NSEvent.removeMonitor($0) }
        panel.orderOut(nil)
        completion(r)
    }
}
