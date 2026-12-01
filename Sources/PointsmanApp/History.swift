import AppKit
import Carbon.HIToolbox
import SwiftUI
import PointsmanCore

// MARK: - History

struct HistoryEntry: Codable, Identifiable {
    var id = UUID()
    var date: Date
    var url: String
    var source: String?
    var destination: Destination
    var reason: String
}

@MainActor final class HistoryStore: ObservableObject {
    static let shared = HistoryStore()
    private let url = appSupportDir.appendingPathComponent("history.json")
    @Published private(set) var entries: [HistoryEntry] = []

    private init() {
        if let d = try? Data(contentsOf: url), let e = try? JSONDecoder().decode([HistoryEntry].self, from: d) { entries = e }
    }

    func add(_ e: HistoryEntry) {
        entries.insert(e, at: 0)
        if entries.count > 500 { entries.removeLast(entries.count - 500) }
        save()
    }

    func clear() { entries = []; save() }

    private func save() { try? JSONEncoder().encode(entries).write(to: url, options: .atomic) }
}

@MainActor final class HistoryWindowController {
    static let shared = HistoryWindowController()
    private var window: NSWindow?
    var reopen: (URL, Destination?) -> Void = { _, _ in }

    func show() {
        if window == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 760, height: 460),
                             styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: false)
            w.title = "Pointsman History"
            w.isReleasedWhenClosed = false
            w.center()
            w.contentView = NSHostingView(rootView: HistoryView(reopen: { [weak self] u, d in self?.reopen(u, d) })
                .environmentObject(HistoryStore.shared))
            window = w
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}

struct HistoryView: View {
    @EnvironmentObject var store: HistoryStore
    let reopen: (URL, Destination?) -> Void
    @State private var query = ""
    @State private var selection: HistoryEntry.ID?

    private var filtered: [HistoryEntry] {
        query.isEmpty ? store.entries : store.entries.filter { $0.url.localizedCaseInsensitiveContains(query) }
    }

    var body: some View {
        VStack(spacing: 0) {
            Table(filtered, selection: $selection) {
                TableColumn("Time") { e in Text(e.date, format: .dateTime.hour().minute().second()).foregroundStyle(.secondary) }
                    .width(70)
                TableColumn("Link") { e in Text(e.url).lineLimit(1).truncationMode(.middle).help(e.url) }
                TableColumn("From") { e in
                    HStack(spacing: 4) {
                        if let s = e.source {
                            Image(nsImage: small(Installed.icon(s)))
                            Text(Installed.appName(s))
                        } else { Text("—").foregroundStyle(.secondary) }
                    }
                }.width(120)
                TableColumn("Opened in") { e in
                    HStack(spacing: 4) {
                        Image(nsImage: small(Catalog.icon(for: e.destination)))
                        Text(Catalog.label(for: e.destination)).lineLimit(1)
                    }
                }.width(170)
                TableColumn("Why") { e in Text(e.reason).font(.caption).foregroundStyle(.secondary).lineLimit(1) }.width(110)
            }
            .contextMenu(forSelectionType: HistoryEntry.ID.self) { ids in
                if let e = store.entries.first(where: { ids.contains($0.id) }), let u = URL(string: e.url) {
                    Button("Open Again") { reopen(u, e.destination) }
                    Button("Open with Picker…") { reopen(u, nil) }
                    Button("Copy Link") { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(e.url, forType: .string) }
                }
            } primaryAction: { ids in
                if let e = store.entries.first(where: { ids.contains($0.id) }), let u = URL(string: e.url) { reopen(u, e.destination) }
            }
            HStack {
                TextField("Search", text: $query).textFieldStyle(.roundedBorder).frame(width: 220)
                Spacer()
                Text("\(store.entries.count) links").foregroundStyle(.secondary).font(.caption)
                Button("Clear History") { store.clear() }
            }
            .padding(10)
        }
    }
}

// MARK: - Global hotkeys (Carbon is still the only public API for system-wide shortcuts)

@MainActor final class Hotkeys {
    static let shared = Hotkeys()
    private var refs: [EventHotKeyRef] = []
    private var actions: [UInt32: () -> Void] = [:]
    private var handlerInstalled = false

    static let keyCodes: [String: Int] = [
        "a": kVK_ANSI_A, "b": kVK_ANSI_B, "c": kVK_ANSI_C, "d": kVK_ANSI_D, "e": kVK_ANSI_E, "f": kVK_ANSI_F, "g": kVK_ANSI_G,
        "h": kVK_ANSI_H, "i": kVK_ANSI_I, "j": kVK_ANSI_J, "k": kVK_ANSI_K, "l": kVK_ANSI_L, "m": kVK_ANSI_M, "n": kVK_ANSI_N,
        "o": kVK_ANSI_O, "p": kVK_ANSI_P, "q": kVK_ANSI_Q, "r": kVK_ANSI_R, "s": kVK_ANSI_S, "t": kVK_ANSI_T, "u": kVK_ANSI_U,
        "v": kVK_ANSI_V, "w": kVK_ANSI_W, "x": kVK_ANSI_X, "y": kVK_ANSI_Y, "z": kVK_ANSI_Z,
        "0": kVK_ANSI_0, "1": kVK_ANSI_1, "2": kVK_ANSI_2, "3": kVK_ANSI_3, "4": kVK_ANSI_4, "5": kVK_ANSI_5,
        "6": kVK_ANSI_6, "7": kVK_ANSI_7, "8": kVK_ANSI_8, "9": kVK_ANSI_9,
    ]

    static func display(_ h: Hotkey) -> String {
        let sym: [Modifier: String] = [.control: "⌃", .option: "⌥", .shift: "⇧", .command: "⌘", .function: "fn"]
        return [Modifier.control, .option, .shift, .command].filter(h.modifiers.contains).compactMap { sym[$0] }.joined() + h.key.uppercased()
    }

    func set(_ hotkeys: [(Hotkey?, () -> Void)]) {
        refs.forEach { UnregisterEventHotKey($0) }
        refs = []; actions = [:]
        installHandler()
        for (i, (hk, action)) in hotkeys.enumerated() {
            guard let hk, let code = Self.keyCodes[hk.key] else { continue }
            var mods: UInt32 = 0
            if hk.modifiers.contains(.command) { mods |= UInt32(cmdKey) }
            if hk.modifiers.contains(.option) { mods |= UInt32(optionKey) }
            if hk.modifiers.contains(.control) { mods |= UInt32(controlKey) }
            if hk.modifiers.contains(.shift) { mods |= UInt32(shiftKey) }
            var ref: EventHotKeyRef?
            let id = EventHotKeyID(signature: OSType(0x4C524B59), id: UInt32(i + 1))  // 'LRKY'
            if RegisterEventHotKey(UInt32(code), mods, id, GetApplicationEventTarget(), 0, &ref) == noErr, let ref {
                refs.append(ref); actions[UInt32(i + 1)] = action
            }
        }
    }

    private func installHandler() {
        guard !handlerInstalled else { return }
        handlerInstalled = true
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var id = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                              MemoryLayout<EventHotKeyID>.size, nil, &id)
            let key = id.id
            DispatchQueue.main.async { MainActor.assumeIsolated { Hotkeys.shared.actions[key]?() } }
            return noErr
        }, 1, &spec, nil, nil)
    }
}
