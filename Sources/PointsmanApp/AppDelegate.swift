import AppKit
import Combine
import PointsmanCore

@MainActor enum AppActions {
    /// Only ever runs on an explicit user click. macOS shows its own confirmation dialog.
    static func makeDefault() async {
        let me = Bundle.main.bundleURL
        for scheme in ["http", "https"] {
            try? await NSWorkspace.shared.setDefaultApplication(at: me, toOpenURLsWithScheme: scheme)
        }
    }
}

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var statusItem: NSStatusItem!
    private let store = ConfigStore.shared
    private let launcher = Launcher()
    private var prompt: PromptController?
    private var bag = Set<AnyCancellable>()
    private var clipboardTimer: Timer?
    private var lastChangeCount = NSPasteboard.general.changeCount

    // Register before launch finishes: a cold launch caused by a link delivers the
    // kAEGetURL event right after this, and it would be lost if registered later.
    func applicationWillFinishLaunching(_ notification: Notification) {
        NSAppleEventManager.shared().setEventHandler(
            self, andSelector: #selector(handleGetURL(_:withReply:)),
            forEventClass: AEEventClass(kInternetEventClass), andEventID: AEEventID(kAEGetURL))
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        if dataDirOverride == nil { NativeHost.installManifests() }
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.image = NSImage(systemSymbolName: "arrow.triangle.branch", accessibilityDescription: "Pointsman")
        let menu = NSMenu()
        menu.delegate = self  // rebuilt every time it opens, so it is never stale
        statusItem.menu = menu

        NSApp.servicesProvider = self
        NSUpdateDynamicServices()
        HistoryWindowController.shared.reopen = { [weak self] u, d in self?.dispatch([u], source: nil, forced: d, forcePrompt: d == nil) }

        store.$config.sink { [weak self] c in self?.apply(c) }.store(in: &bag)
        // Pick up hand edits to config.json without waiting for the next link (one stat() per second).
        Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in MainActor.assumeIsolated { ConfigStore.shared.reloadIfChanged() } }
        EventLog.write(["event": "launched", "t": EventLog.now()])

        if !UserDefaults.standard.bool(forKey: "onboarded") {
            UserDefaults.standard.set(true, forKey: "onboarded")
            SettingsWindowController.shared.show()
        }
    }

    /// Re-opening the app from Finder/Spotlight shows Settings (it has no Dock icon).
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        SettingsWindowController.shared.show(); return false
    }

    private func apply(_ c: Config) {
        Hotkeys.shared.set([
            (c.openClipboardInPrimary, { [weak self] in self?.openClipboard(alternative: false) }),
            (c.openClipboardInAlternative, { [weak self] in self?.openClipboard(alternative: true) }),
        ])
        clipboardTimer?.invalidate()
        clipboardTimer = nil
        if c.stripMailtoOnCopy {
            clipboardTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.checkClipboard() }
            }
        }
    }

    // MARK: Incoming links

    @objc func handleGetURL(_ event: NSAppleEventDescriptor, withReply reply: NSAppleEventDescriptor) {
        let t0 = EventLog.now()
        // Read modifier state first: the longer we wait, the more likely the user released the key.
        let mods = ModifierProbe.capture()
        guard let s = event.paramDescriptor(forKeyword: keyDirectObject)?.stringValue, let url = URL(string: s) else { return }

        if let cmd = ControlCommand.parse(url) {
            switch cmd.kind {
            case .open: dispatch(cmd.urls, source: cmd.source ?? SourceProbe.capture(event).chosenBundleID, forced: cmd.forced,
                                 forcePrompt: cmd.forcePrompt, background: cmd.background)
            case .grantProfiles: ProfileAccess.requestGrant()
            case .settings: SettingsWindowController.shared.show(tab: cmd.tab.flatMap { t in SettingsTab.allCases.first { $0.rawValue.lowercased() == t.lowercased() } } ?? .general)
            case .unknown(let v): EventLog.write(["event": "unknown-control", "verb": v])
            }
            return
        }
        let source = SourceProbe.capture(event)
        dispatch([url], source: source.chosenBundleID, modifiers: mods.chosen,
                 log: ["t_received": t0, "source": source.json, "modifiers": mods.json])
    }

    /// Route and open one or more links. `forced` skips rules (URL scheme `app=`, history "Open Again").
    func dispatch(_ urls: [URL], source: String?, modifiers: Set<Modifier> = [], forced: Destination? = nil,
                  forcePrompt: Bool = false, background: Bool = false, log extra: [String: Any] = [:]) {
        guard !urls.isEmpty else { return }
        store.reloadIfChanged()
        let config = store.config

        let go: ([URL]) -> Void = { [weak self] expanded in
            guard let self else { return }
            var decision = Router.route(LinkInput(url: expanded[0], sourceBundleID: source, modifiers: modifiers),
                                        config: config, env: Installed.environment())
            let finalURLs = [decision.url] + expanded.dropFirst().map {
                Router.route(LinkInput(url: $0, sourceBundleID: source), config: config, env: Installed.environment()).url
            }
            if let forced { decision.destination = forced; decision.trace.append("forced") }
            if forcePrompt { decision.destination = .prompt; decision.trace.append("forced-prompt") }
            if case .prompt = decision.destination {
                self.showPrompt(finalURLs, source: source, decision: decision, extra: extra)
                return
            }
            self.open(finalURLs, in: decision.destination, options: OpenOptions(background: background),
                      source: source, decision: decision, extra: extra)
        }

        if config.expandShortURLs {
            ShortURLExpander.expand(urls[0]) { u in DispatchQueue.main.async { MainActor.assumeIsolated { go([u] + urls.dropFirst()) } } }
        } else {
            go(urls)
        }
    }

    private func open(_ urls: [URL], in d: Destination, options: OpenOptions, source: String?, decision: RouteDecision, extra: [String: Any]) {
        var log = extra
        log["event"] = "url"; log["url"] = urls[0].absoluteString; log["destination"] = d.description; log["trace"] = decision.trace
        if let token = URLComponents(url: urls[0], resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "pmtoken" })?.value {
            log["token"] = token
        }
        let reason = decision.trace.last ?? ""
        launcher.open(urls, in: d, options: options) { error in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    log["t_dispatched"] = EventLog.now()
                    if let error { log["error"] = error }
                    EventLog.write(log)
                    if ConfigStore.shared.config.keepHistory {
                        for u in urls { HistoryStore.shared.add(HistoryEntry(date: Date(), url: u.absoluteString, source: source, destination: d, reason: reason)) }
                    }
                }
            }
        }
    }

    private func showPrompt(_ urls: [URL], source: String?, decision: RouteDecision, extra: [String: Any]) {
        let choices = Catalog.shown(config: store.config)
        var log = extra
        log["event"] = "url"; log["url"] = urls[0].absoluteString; log["destination"] = "prompt"; log["trace"] = decision.trace
        log["picker"] = choices.map { Catalog.label(for: $0.destination) }
        EventLog.write(log)
        prompt = PromptController(urls: urls, source: source, choices: choices) { [weak self] result in
            guard let self else { return }
            switch result {
            case .cancel: break
            case .copy: self.launcher.open(urls, in: .copy) { _ in }
            case .open(let d, let opts, let always):
                if always { self.store.config = RuleFactory.alwaysOpen(urls[0], in: d, config: self.store.config) }
                var dec = decision; dec.trace.append(always ? "picker:always" : "picker")
                self.open(urls, in: d, options: opts, source: source, decision: dec, extra: [:])
            }
            self.prompt = nil
        }
        prompt?.show()
    }

    // MARK: Clipboard

    private func openClipboard(alternative: Bool) {
        guard let s = NSPasteboard.general.string(forType: .string) else { return }
        let urls = Self.extractURLs(s)
        guard !urls.isEmpty else { NSSound.beep(); return }
        if alternative {
            let alt = store.config.alternative
            dispatch(urls, source: nil, forced: alt == .prompt ? nil : alt, forcePrompt: alt == .prompt)
        } else {
            dispatch(urls, source: nil)
        }
    }

    private func checkClipboard() {
        let pb = NSPasteboard.general
        guard pb.changeCount != lastChangeCount else { return }
        lastChangeCount = pb.changeCount
        if let s = pb.string(forType: .string), let stripped = MailtoStrip.strip(s) {
            pb.clearContents(); pb.setString(stripped, forType: .string)
            lastChangeCount = pb.changeCount
        }
    }

    static func extractURLs(_ text: String) -> [URL] {
        guard let det = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else { return [] }
        return det.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap(\.url)
            .filter { ["http", "https"].contains($0.scheme?.lowercased() ?? "") }
    }

    // MARK: Services ("Open URLs with Pointsman")

    @objc func openURLs(_ pboard: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        servicesOpen(pboard, prompt: NSEvent.modifierFlags.contains(.option))
    }

    @objc func openURLsWithPrompt(_ pboard: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        servicesOpen(pboard, prompt: true)
    }

    private func servicesOpen(_ pboard: NSPasteboard, prompt: Bool) {
        var urls = ((pboard.readObjects(forClasses: [NSURL.self]) as? [URL]) ?? []).filter { $0.scheme?.hasPrefix("http") == true }
        if urls.isEmpty, let s = pboard.string(forType: .string) { urls = Self.extractURLs(s) }
        EventLog.write(["event": "service", "count": urls.count, "prompt": prompt])
        dispatch(urls, source: nil, forcePrompt: prompt, background: NSEvent.modifierFlags.contains(.shift))
    }

    // MARK: Menu bar

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let c = store.config
        if !Installed.isDefaultBrowser {
            let warn = NSMenuItem(title: "Not the Default Browser — Fix…", action: #selector(makeDefault), keyEquivalent: "")
            warn.image = NSImage(systemSymbolName: "exclamationmark.triangle.fill", accessibilityDescription: nil)
            warn.target = self
            menu.addItem(warn); menu.addItem(.separator())
        }

        menu.addItem(NSMenuItem.sectionHeader(title: "Primary Browser"))
        let choices = Catalog.shown(config: c)
        for (i, choice) in choices.enumerated() {
            // AppKit pairs an alternate with the item above it only if both have the same key equivalent.
            let key = i < 9 ? "\(i + 1)" : ""
            let item = NSMenuItem(title: Catalog.label(for: choice.destination), action: #selector(setPrimary(_:)), keyEquivalent: key)
            item.keyEquivalentModifierMask = []
            item.target = self
            item.representedObject = choice.destination
            item.image = small(Catalog.icon(for: choice.destination))
            item.state = c.primary == choice.destination ? .on : .off
            menu.addItem(item)
            // Hold Option: launch the browser instead (⌥1…⌥9 by position).
            let alt = NSMenuItem(title: "Launch \(Catalog.label(for: choice.destination))", action: #selector(launchBrowser(_:)),
                                 keyEquivalent: key)
            alt.keyEquivalentModifierMask = .option
            alt.isAlternate = true
            alt.target = self
            alt.representedObject = choice.destination
            alt.image = item.image
            menu.addItem(alt)
        }
        let ask = NSMenuItem(title: "Ask Every Time", action: #selector(setPrimary(_:)), keyEquivalent: "")
        ask.target = self; ask.representedObject = Destination.prompt; ask.state = c.primary == .prompt ? .on : .off
        ask.image = small(Catalog.icon(for: .prompt))
        menu.addItem(ask)

        menu.addItem(.separator())
        let fn = NSMenuItem(title: "When Holding Fn", action: nil, keyEquivalent: "")
        let sub = NSMenu()
        for d in [Destination.prompt] + choices.map(\.destination) {
            let it = NSMenuItem(title: Catalog.label(for: d), action: #selector(setAlternative(_:)), keyEquivalent: "")
            it.target = self; it.representedObject = d; it.state = c.alternative == d ? .on : .off
            it.image = small(Catalog.icon(for: d))
            sub.addItem(it)
        }
        fn.submenu = sub
        menu.addItem(fn)
        if !ProfileAccess.missing().isEmpty {
            add(menu, "Grant Access to Browser Profiles…", #selector(grantProfiles), "")
        }
        menu.addItem(.separator())
        add(menu, "Open Copied Link", #selector(openCopied), "")
        add(menu, "History…", #selector(showHistory), "y")
        add(menu, "Settings…", #selector(showSettings), ",")
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit Pointsman", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
    }

    private func add(_ menu: NSMenu, _ title: String, _ sel: Selector, _ key: String) {
        let i = NSMenuItem(title: title, action: sel, keyEquivalent: key); i.target = self; menu.addItem(i)
    }

    @objc private func setPrimary(_ s: NSMenuItem) { if let d = s.representedObject as? Destination { store.config.primary = d } }
    @objc private func setAlternative(_ s: NSMenuItem) { if let d = s.representedObject as? Destination { store.config.alternative = d } }
    @objc private func launchBrowser(_ s: NSMenuItem) { if let d = s.representedObject as? Destination { launcher.launch(d) } }
    @objc private func makeDefault() { Task { await AppActions.makeDefault() } }
    @objc private func grantProfiles() { ProfileAccess.requestGrant() }
    @objc private func openCopied() { openClipboard(alternative: false) }
    @objc private func showHistory() { HistoryWindowController.shared.show() }
    @objc private func showSettings() { SettingsWindowController.shared.show() }
}
