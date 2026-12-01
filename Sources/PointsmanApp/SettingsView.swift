import AppKit
import ServiceManagement
import SwiftUI
import PointsmanCore

@MainActor final class SettingsWindowController {
    static let shared = SettingsWindowController()
    private var window: NSWindow?

    func show(tab: SettingsTab = .general) {
        if window == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 720, height: 520),
                             styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
            w.title = "Pointsman Settings"
            w.isReleasedWhenClosed = false
            w.center()
            window = w
        }
        window?.contentView = NSHostingView(rootView: SettingsView(tab: tab).environmentObject(ConfigStore.shared))
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}

enum SettingsTab: String, CaseIterable, Identifiable {
    case general = "General", browsers = "Browsers", rules = "Rules", apps = "Apps", advanced = "Advanced", extras = "Extras"
    var id: String { rawValue }
    var symbol: String {
        switch self {
        case .general: return "gearshape"
        case .browsers: return "safari"
        case .rules: return "arrow.triangle.branch"
        case .apps: return "app.badge"
        case .advanced: return "slider.horizontal.3"
        case .extras: return "sparkles"
        }
    }
}

struct SettingsView: View {
    @State var tab: SettingsTab
    var body: some View {
        TabView(selection: $tab) {
            ForEach(SettingsTab.allCases) { t in
                Group {
                    switch t {
                    case .general: GeneralTab()
                    case .browsers: BrowsersTab()
                    case .rules: RulesTab()
                    case .apps: AppsTab()
                    case .advanced: AdvancedTab()
                    case .extras: ExtrasTab()
                    }
                }
                .padding(.top, 10).padding(.horizontal, 4)
                .tabItem { Label(t.rawValue, systemImage: t.symbol) }
                .tag(t)
            }
        }
        .padding(20)
        .frame(minWidth: 680, minHeight: 480)
    }
}

// MARK: - Shared controls

/// Pop-up for choosing any destination: browsers, profiles, private windows, prompt, copy, another app, a shortcut.
struct DestinationMenu: View {
    @Binding var destination: Destination
    var allowPrompt = true
    @State private var askShortcut = false
    @State private var shortcutName = ""

    var body: some View {
        Menu {
            ForEach(groupedChoices(), id: \.0) { group, items in
                Section(group) {
                    ForEach(items) { c in
                        Button { destination = c.destination } label: { Label { Text(c.title) } icon: { Image(nsImage: small(Catalog.icon(for: c.destination))) } }
                    }
                }
            }
            Divider()
            if allowPrompt { Button("Ask Every Time (picker)") { destination = .prompt } }
            Button("Copy Link") { destination = .copy }
            Button("Run Shortcut…") { askShortcut = true }
            Button("Other App…") { pickApp() }
        } label: {
            HStack(spacing: 6) {
                Image(nsImage: small(Catalog.icon(for: destination)))
                Text(Catalog.label(for: destination))
            }
        }
        .fixedSize()
        .alert("Shortcut name", isPresented: $askShortcut) {
            TextField("e.g. Save to Reading List", text: $shortcutName)
            Button("Use") { if !shortcutName.isEmpty { destination = .shortcut(name: shortcutName) } }
            Button("Cancel", role: .cancel) {}
        } message: { Text("The shortcut receives the link as text input.") }
    }

    private func groupedChoices() -> [(String, [Choice])] {
        var groups: [(String, [Choice])] = []
        for c in Catalog.available() {
            let g = c.subtitle ?? c.title
            if let i = groups.firstIndex(where: { $0.0 == g }) { groups[i].1.append(c) } else { groups.append((g, [c])) }
        }
        return groups
    }

    private func pickApp() {
        let p = NSOpenPanel()
        p.allowedContentTypes = [.application]
        p.directoryURL = URL(fileURLWithPath: "/Applications")
        if p.runModal() == .OK, let u = p.url, let id = Bundle(url: u)?.bundleIdentifier { destination = .app(bundleID: id) }
    }
}

func small(_ image: NSImage) -> NSImage {
    let copy = image.copy() as! NSImage
    copy.size = NSSize(width: 16, height: 16)
    return copy
}

// MARK: - General

struct GeneralTab: View {
    @EnvironmentObject var store: ConfigStore
    @State private var isDefault = Installed.isDefaultBrowser
    @State private var loginEnabled = SMAppService.mainApp.status == .enabled
    @State private var loginNote = ""

    var body: some View {
        Form {
            Section {
                HStack {
                    Image(systemName: isDefault ? "checkmark.seal.fill" : "exclamationmark.triangle.fill")
                        .foregroundStyle(isDefault ? .green : .orange)
                    Text(isDefault ? "Pointsman is your default browser." : "Pointsman is not your default browser, so it can't route links.")
                    Spacer()
                    if !isDefault {
                        Button("Make Default…") {
                            Task {
                                await AppActions.makeDefault()
                                isDefault = Installed.isDefaultBrowser
                            }
                        }
                    }
                }
            }
            Section("Where links open") {
                LabeledContent("Primary browser") { DestinationMenu(destination: $store.config.primary) }
                Text("Choose “Ask Every Time” to see the picker for every link.").font(.caption).foregroundStyle(.secondary)
                LabeledContent("When holding Fn (🌐)") { DestinationMenu(destination: $store.config.alternative) }
                Text("Rules can also show the picker only for some apps or websites.").font(.caption).foregroundStyle(.secondary)
            }
            Section("Startup") {
                Toggle("Open at login", isOn: Binding(get: { loginEnabled }, set: { on in
                    do {
                        if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                        loginNote = SMAppService.mainApp.status == .requiresApproval ? "Approve Pointsman in System Settings › General › Login Items." : ""
                    } catch { loginNote = error.localizedDescription }
                    loginEnabled = SMAppService.mainApp.status == .enabled
                }))
                if !loginNote.isEmpty { Text(loginNote).font(.caption).foregroundStyle(.secondary) }
            }
            Section {
                HStack {
                    Button("Open config.json") { NSWorkspace.shared.open(store.url) }
                    Button("Show Log") { NSWorkspace.shared.open(EventLog.url) }
                    Spacer()
                }
            } footer: { Text("Every setting lives in a plain JSON file you can edit, back up or share.").font(.caption) }
        }
        .formStyle(.grouped)
    }
}

// MARK: - Browsers

struct BrowsersTab: View {
    @EnvironmentObject var store: ConfigStore
    @State private var list: [ShownBrowser] = []
    @State private var missing: [String] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Shown in the picker and the menu bar, in this order. Drag to reorder. Assign a letter to pick it from the keyboard.")
                .font(.callout).foregroundStyle(.secondary)
            List {
                ForEach($list) { $item in
                    let c = Catalog.choice(for: item.destination)
                    HStack(spacing: 10) {
                        Toggle("", isOn: $item.enabled).labelsHidden()
                        Image(nsImage: small(Catalog.icon(for: item.destination)))
                        VStack(alignment: .leading, spacing: 0) {
                            Text(c.title)
                            if let s = c.subtitle { Text(s).font(.caption).foregroundStyle(.secondary) }
                        }
                        Spacer()
                        TextField("Key", text: Binding(get: { item.key ?? "" }, set: { v in
                            item.key = v.isEmpty ? nil : String(v.suffix(1)).lowercased()
                        }))
                        .frame(width: 44).multilineTextAlignment(.center)
                    }
                    .opacity(item.enabled ? 1 : 0.55)
                }
                .onMove { list.move(fromOffsets: $0, toOffset: $1) }
            }
            .listStyle(.bordered(alternatesRowBackgrounds: true))
            HStack {
                if missing.isEmpty {
                    Label("Browser profiles: access granted", systemImage: "checkmark.circle").foregroundStyle(.secondary)
                } else {
                    Label("Can't read profiles for \(missing.joined(separator: ", ")).", systemImage: "person.crop.circle.badge.exclamationmark")
                    Button("Grant Access…") { ProfileAccess.requestGrant(); refresh() }
                }
                Spacer()
                Button("Reset Order") { store.config.shownBrowsers = []; refresh() }
            }
        }
        .onAppear(perform: refresh)
        .onChange(of: list) { _, new in
            // Only persist real edits: an untouched list stays [] so new browsers/profiles appear automatically.
            var pristine = store.config; pristine.shownBrowsers = []
            store.config.shownBrowsers = new == Catalog.editableList(config: pristine) ? [] : new
        }
    }

    private func refresh() {
        list = Catalog.editableList(config: store.config)
        missing = ProfileAccess.missing().map(\.name)
    }
}

// MARK: - Rules

struct RulesTab: View {
    @EnvironmentObject var store: ConfigStore
    @State private var selection: String?
    @State private var testURL = ""
    @State private var testSource = ""

    var body: some View {
        HStack(spacing: 14) {
            VStack(spacing: 6) {
                List(selection: $selection) {
                    ForEach($store.config.rules) { $rule in
                        HStack {
                            Toggle("", isOn: $rule.enabled).labelsHidden()
                            VStack(alignment: .leading, spacing: 1) {
                                Text(rule.name.isEmpty ? "Untitled" : rule.name)
                                Text(Catalog.label(for: rule.destination)).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        .tag(rule.id)
                    }
                    .onMove { store.config.rules.move(fromOffsets: $0, toOffset: $1) }
                }
                .listStyle(.bordered)
                HStack {
                    Button { add() } label: { Image(systemName: "plus") }
                    Button { remove() } label: { Image(systemName: "minus") }.disabled(selection == nil)
                    Spacer()
                    Text("First match wins").font(.caption).foregroundStyle(.secondary)
                }
            }
            .frame(width: 230)

            if let i = store.config.rules.firstIndex(where: { $0.id == selection }) {
                RuleEditor(rule: $store.config.rules[i])
            } else {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Rules send links to a browser, profile or app based on the website and the app you clicked in.")
                        .foregroundStyle(.secondary)
                    Text("Tip: in the picker, ⌘-click a browser to create a rule for that website.").font(.caption).foregroundStyle(.secondary)
                    Spacer()
                }
                .frame(maxWidth: .infinity, alignment: .topLeading)
            }
        }
        .safeAreaInset(edge: .bottom) { tester }
    }

    private var tester: some View {
        let d: RouteDecision? = URL(string: testURL).flatMap { u in
            u.scheme == nil ? nil : Router.route(LinkInput(url: u, sourceBundleID: testSource.isEmpty ? nil : testSource),
                                                  config: store.config, env: Installed.environment())
        }
        return GroupBox {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    TextField("Test a URL, e.g. https://shop.example/x", text: $testURL)
                    TextField("from app (bundle ID, optional)", text: $testSource).frame(width: 220)
                }
                if let d {
                    HStack(spacing: 6) {
                        Image(nsImage: small(Catalog.icon(for: d.destination)))
                        Text(Catalog.label(for: d.destination)).bold()
                        Text("·").foregroundStyle(.secondary)
                        Text(d.trace.joined(separator: " → ")).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                    if d.url.absoluteString != testURL {
                        Text(d.url.absoluteString).font(.caption.monospaced()).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                    }
                }
            }
        } label: { Text("Try it") }
    }

    private func add() {
        let r = Rule(name: "New Rule", destination: store.config.primary)
        store.config.rules.insert(r, at: 0)
        selection = r.id
    }

    private func remove() {
        store.config.rules.removeAll { $0.id == selection }
        selection = nil
    }
}

struct RuleEditor: View {
    @Binding var rule: Rule
    @State private var showScript = false

    var body: some View {
        Form {
            TextField("Name", text: $rule.name)
            LabeledContent("Open in") { DestinationMenu(destination: $rule.destination) }
            Section("Match links (all filled-in fields must match)") {
                TextField("Websites", text: listBinding(\.hosts), prompt: Text("figma.com, *.corp.example, github.com/acme"))
                LabeledContent("Clicked in app") {
                    HStack {
                        Text(rule.sourceApps.isEmpty ? "Any app" : rule.sourceApps.map(Installed.appName).joined(separator: ", "))
                            .foregroundStyle(rule.sourceApps.isEmpty ? .secondary : .primary)
                        Spacer()
                        Button("Add App…") { addSourceApp() }
                        if !rule.sourceApps.isEmpty { Button("Clear") { rule.sourceApps = [] } }
                    }
                }
                TextField("URL pattern (regex)", text: Binding(get: { rule.urlRegex ?? "" }, set: { rule.urlRegex = $0.isEmpty ? nil : $0 }),
                          prompt: Text("optional"))
            }
            Section {
                DisclosureGroup("Transform URL after matching", isExpanded: $showScript) {
                    ScriptEditor(script: Binding(get: { rule.transform ?? "" }, set: { rule.transform = $0.isEmpty ? nil : $0 }))
                }
            }
        }
        .formStyle(.grouped)
        .onAppear { showScript = rule.transform != nil }
    }

    private func listBinding(_ kp: WritableKeyPath<Rule, [String]>) -> Binding<String> {
        Binding(get: { rule[keyPath: kp].joined(separator: ", ") },
                set: { rule[keyPath: kp] = $0.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty } })
    }

    private func addSourceApp() {
        let p = NSOpenPanel()
        p.allowedContentTypes = [.application]
        p.allowsMultipleSelection = true
        p.directoryURL = URL(fileURLWithPath: "/Applications")
        guard p.runModal() == .OK else { return }
        for u in p.urls { if let id = Bundle(url: u)?.bundleIdentifier, !rule.sourceApps.contains(id) { rule.sourceApps.append(id) } }
    }
}

struct ScriptEditor: View {
    @Binding var script: String
    @State private var sample = "https://example.com/?target=https%3A%2F%2Fgithub.com"
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            TextEditor(text: $script)
                .font(.system(size: 12, design: .monospaced))
                .frame(minHeight: 90)
                .overlay(alignment: .topLeading) {
                    if script.isEmpty {
                        Text("function transform(url) {\n  return url\n}").font(.system(size: 12, design: .monospaced))
                            .foregroundStyle(.tertiary).padding(6).allowsHitTesting(false)
                    }
                }
            HStack {
                TextField("Sample URL", text: $sample)
                if let u = URL(string: sample), !script.isEmpty {
                    switch ScriptTransform.run(script, on: u) {
                    case .changed(let out): Text("→ \(out.absoluteString)").font(.caption).lineLimit(1).truncationMode(.middle)
                    case .unchanged: Text("unchanged").font(.caption).foregroundStyle(.secondary)
                    case .failed(let e): Text("error: \(e)").font(.caption).foregroundStyle(.red).lineLimit(2)
                    }
                }
            }
        }
    }
}

// MARK: - Apps

struct AppsTab: View {
    @EnvironmentObject var store: ConfigStore
    private let rows: [(String, String, String, String)] = [
        ("zoom", "Zoom", "us.zoom.xos", "Zoom meeting links open in the Zoom app"),
        ("teams", "Microsoft Teams", "com.microsoft.teams2", "Teams meeting links open in the Teams app"),
        ("figma", "Figma", "com.figma.Desktop", "Figma files open in the Figma app"),
        ("meet", "Google Meet", AppRoutes.meetBundleID, "Meet links open in Chrome"),
    ]
    var body: some View {
        Form {
            Section {
                Toggle("Open links in their desktop apps", isOn: $store.config.builtInAppRoutes)
            } footer: { Text("These need no rule. A rule for the same link wins.").font(.caption) }
            Section {
                ForEach(rows, id: \.0) { key, name, id, detail in
                    let installed = Installed.appURL(id) != nil
                    Toggle(isOn: Binding(get: { !store.config.disabledAppRoutes.contains(key) }, set: { on in
                        store.config.disabledAppRoutes.removeAll { $0 == key }
                        if !on { store.config.disabledAppRoutes.append(key) }
                    })) {
                        HStack {
                            Image(nsImage: small(Installed.icon(id)))
                            VStack(alignment: .leading) {
                                Text(name)
                                Text(installed ? detail : "Not installed").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                    .disabled(!store.config.builtInAppRoutes || !installed)
                }
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - Advanced

struct AdvancedTab: View {
    @EnvironmentObject var store: ConfigStore
    var body: some View {
        Form {
            Section {
                ScriptEditor(script: Binding(get: { store.config.globalTransform ?? "" },
                                             set: { store.config.globalTransform = $0.isEmpty ? nil : $0 }))
            } header: { Text("Transform every link before rules match") } footer: {
                Text("Runs after redirect unwrapping and tracking removal. If the script fails, the link continues unchanged and the error is logged.")
                    .font(.caption)
            }
            Section("Keyboard shortcuts (anywhere)") {
                LabeledContent("Open copied link in primary browser") { HotkeyRecorder(hotkey: $store.config.openClipboardInPrimary) }
                LabeledContent("Open copied link in Fn browser") { HotkeyRecorder(hotkey: $store.config.openClipboardInAlternative) }
            }
            Section {
                Toggle("Keep history of opened links", isOn: $store.config.keepHistory)
            }
        }
        .formStyle(.grouped)
    }
}

struct HotkeyRecorder: View {
    @Binding var hotkey: Hotkey?
    @State private var recording = false
    @State private var monitor: Any?

    var body: some View {
        HStack {
            Button(recording ? "Type shortcut…" : (hotkey.map(Hotkeys.display) ?? "Record Shortcut")) { start() }
            if hotkey != nil { Button { hotkey = nil } label: { Image(systemName: "xmark.circle.fill") }.buttonStyle(.borderless) }
        }
    }

    private func start() {
        recording = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { e in
            defer { recording = false; if let m = monitor { NSEvent.removeMonitor(m) }; monitor = nil }
            if e.keyCode == 53 { return nil }
            let f = e.modifierFlags
            var mods: [Modifier] = []
            if f.contains(.control) { mods.append(.control) }
            if f.contains(.option) { mods.append(.option) }
            if f.contains(.shift) { mods.append(.shift) }
            if f.contains(.command) { mods.append(.command) }
            guard !mods.isEmpty, let k = e.charactersIgnoringModifiers?.lowercased(), Hotkeys.keyCodes[k] != nil else { return nil }
            hotkey = Hotkey(key: k, modifiers: mods)
            return nil
        }
    }
}

// MARK: - Extras

struct ExtrasTab: View {
    @EnvironmentObject var store: ConfigStore
    var body: some View {
        Form {
            Section("Clean links") {
                Toggle("Remove tracking parameters (utm_…, fbclid, gclid…)", isOn: $store.config.stripTracking)
                Toggle("Resolve redirect wrappers (Outlook SafeLinks, Google, Slack, Proofpoint…)", isOn: $store.config.unwrapRedirects)
                Toggle("Expand short links (t.co, bit.ly…) — makes one network request", isOn: $store.config.expandShortURLs)
                Toggle("Force HTTPS for links no rule handles (except local addresses)", isOn: $store.config.forceHTTPS)
            }
            Section("Clipboard") {
                Toggle("Remove leading “mailto:” when copying email addresses", isOn: $store.config.stripMailtoOnCopy)
            }
        }
        .formStyle(.grouped)
    }
}
