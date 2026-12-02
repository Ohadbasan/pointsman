import Foundation
import Testing
@testable import PointsmanCore

struct CorpusCase: Decodable, CustomTestStringConvertible {
    let note: String
    let url: String
    let source: String?
    let modifiers: [Modifier]?
    let expectURL: String
    let expect: Destination
    var testDescription: String { note }
}

func fixture(_ name: String) throws -> Data {
    let url = try #require(Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Fixtures"))
    return try Data(contentsOf: url)
}

let corpus: [CorpusCase] = (try? JSONDecoder().decode([CorpusCase].self, from: fixture("corpus"))) ?? []

@Suite struct GoldenCorpus {
    @Test func corpusLoaded() { #expect(corpus.count >= 25) }

    @Test(arguments: corpus)
    func routes(_ c: CorpusCase) throws {
        let config = try Config.decode(fixture("config"))
        let input = LinkInput(url: try #require(URL(string: c.url)), sourceBundleID: c.source, modifiers: Set(c.modifiers ?? []))
        let d = Router.route(input, config: config)
        #expect(d.url.absoluteString == c.expectURL, "trace: \(d.trace)")
        #expect(d.destination == c.expect, "trace: \(d.trace)")
    }
}

@Suite struct Units {
    @Test func builtInRoutesSkippedWhenAppMissing() throws {
        let config = Config(primary: .browser(bundleID: "com.apple.Safari"))
        let env = Environment(installedBundleIDs: ["com.apple.Safari"])
        let d = Router.route(LinkInput(url: URL(string: "https://zoom.us/j/123")!), config: config, env: env)
        #expect(d.destination == .browser(bundleID: "com.apple.Safari"))
        #expect(d.url.absoluteString == "https://zoom.us/j/123")
    }

    @Test func togglesOff() throws {
        var config = Config(primary: .browser(bundleID: "x"))
        config.stripTracking = false
        config.unwrapRedirects = false
        let raw = "https://slack-redir.net/link?url=https%3A%2F%2Fa.com%2F%3Futm_source%3Dx"
        let d = Router.route(LinkInput(url: URL(string: raw)!), config: config)
        #expect(d.url.absoluteString == raw)
    }

    @Test func ruleWithNoMatchersNeverMatches() {
        let r = Rule(name: "empty", destination: .prompt)
        #expect(!Router.matches(r, url: URL(string: "https://a.com")!, source: nil))
    }

    @Test func wildcardMatchesSubdomainsOnly() {
        let u1 = URL(string: "https://corp.example/")!, u2 = URL(string: "https://wiki.corp.example/")!
        #expect(!Router.hostPatternMatches("*.corp.example", url: u1))
        #expect(Router.hostPatternMatches("*.corp.example", url: u2))
    }

    @Test func configRoundTripsAsPlainJSON() throws {
        let config = try Config.decode(fixture("config"))
        let again = try Config.decode(config.encoded())
        #expect(again == config)
        let text = String(decoding: try config.encoded(), as: UTF8.self)
        #expect(text.contains(#""type" : "profile""#))
    }

    @Test func chromiumProfiles() throws {
        let json = #"{"profile":{"profiles_order":["Default","Profile 8"],"info_cache":{"Default":{"name":"Me"},"Profile 8":{"name":"Work"}}}}"#
        let p = ProfileParser.chromium(localState: Data(json.utf8))
        #expect(p == [BrowserProfile(id: "Default", displayName: "Me"), BrowserProfile(id: "Profile 8", displayName: "Work")])
    }

    @Test func firefoxProfiles() {
        let ini = "[General]\nStartWithLastProfile=1\n[Profile0]\nName=default-release\nPath=x\n[Install1]\nDefault=x\n[Profile1]\nName=work\n"
        #expect(ProfileParser.firefox(profilesIni: ini).map(\.id) == ["default-release", "work"])
    }

    @Test func launchArgs() {
        let u = URL(string: "https://a.com")!
        #expect(LaunchArguments.forDestination(.browserProfile(bundleID: "com.google.Chrome", profile: "Profile 8"), url: u)
                == ["--profile-directory=Profile 8", "https://a.com"])
        #expect(LaunchArguments.forDestination(.privateWindow(bundleID: "org.mozilla.firefox"), url: u)
                == ["-private-window", "https://a.com"])
        #expect(LaunchArguments.forDestination(.browserProfile(bundleID: "com.apple.Safari", profile: "x"), url: u) == nil)
    }
}

@Suite struct Parity {
    let base = Config(primary: .browser(bundleID: "com.apple.Safari"))

    @Test func forceHTTPSOnlyForUnruledPublicHosts() {
        var c = base; c.forceHTTPS = true
        #expect(Router.route(LinkInput(url: URL(string: "http://example.com/a")!), config: c).url.absoluteString == "https://example.com/a")
        for local in ["http://localhost:3000/", "http://192.168.1.5/", "http://printer.local/", "http://intranet/", "http://10.0.0.1/"] {
            #expect(Router.route(LinkInput(url: URL(string: local)!), config: c).url.absoluteString == local)
        }
        c.rules = [Rule(name: "r", hosts: ["example.com"], destination: .browser(bundleID: "x"))]
        #expect(Router.route(LinkInput(url: URL(string: "http://example.com/")!), config: c).url.absoluteString == "http://example.com/")
    }

    @Test func globalScriptRunsBeforeRules() {
        var c = base
        c.globalTransform = #"function transform(u){ var m = u.match(/[?&]target=([^&]+)/); return m ? decodeURIComponent(m[1]) : u }"#
        c.rules = [Rule(name: "gh", hosts: ["github.com"], destination: .browser(bundleID: "org.mozilla.firefox"))]
        let d = Router.route(LinkInput(url: URL(string: "https://guard.corp/x?target=https%3A%2F%2Fgithub.com%2Fa")!), config: c)
        #expect(d.url.absoluteString == "https://github.com/a")
        #expect(d.destination == .browser(bundleID: "org.mozilla.firefox"))
    }

    @Test func brokenScriptKeepsURL() {
        var c = base; c.globalTransform = "function transform(u){ throw new Error('boom') }"
        let d = Router.route(LinkInput(url: URL(string: "https://a.com/")!), config: c)
        #expect(d.url.absoluteString == "https://a.com/")
        #expect(d.trace.contains { $0.hasPrefix("script:global:failed") })
    }

    @Test func ruleScriptRunsAfterMatch() {
        var c = base
        c.rules = [Rule(name: "spotify", hosts: ["open.spotify.com"], destination: .browser(bundleID: "x"),
                        transform: "function transform(u){ return u.replace('open.spotify.com','example.com') }")]
        let d = Router.route(LinkInput(url: URL(string: "https://open.spotify.com/track/1")!), config: c)
        #expect(d.url.absoluteString == "https://example.com/track/1")
    }

    @Test func disabledBuiltInRoute() {
        var c = base; c.disabledAppRoutes = ["zoom"]
        #expect(Router.route(LinkInput(url: URL(string: "https://zoom.us/j/1")!), config: c).destination == .browser(bundleID: "com.apple.Safari"))
    }

    @Test func controlURL() {
        let cmd = ControlCommand.parse(URL(string: "pointsman:open?url=https%3A%2F%2Fa.com&url=https%3A%2F%2Fb.com&app=com.google.Chrome&profile=Profile%208&prompt")!)!
        #expect(cmd.kind == .open)
        #expect(cmd.urls.map(\.absoluteString) == ["https://a.com", "https://b.com"])
        #expect(cmd.forced == .browserProfile(bundleID: "com.google.Chrome", profile: "Profile 8"))
        #expect(cmd.forcePrompt)
        let priv = ControlCommand.parse(URL(string: "pointsman://open?url=https%3A%2F%2Fa.com&app=privateBrowser:org.mozilla.firefox")!)!
        #expect(priv.forced == .privateWindow(bundleID: "org.mozilla.firefox"))
        #expect(ControlCommand.parse(URL(string: "pointsman://grant-profiles")!)?.kind == .grantProfiles)
        let s = ControlCommand.parse(URL(string: "pointsman:settings?tab=rules")!)!
        #expect(ControlCommand.parse(URL(string: "pointsman:open?url=https%3A%2F%2Fa.com&source=com.google.Chrome")!)?.source == "com.google.Chrome")
        #expect(s.kind == .settings && s.tab == "rules")
    }

    @Test func mailto() {
        #expect(MailtoStrip.strip("mailto:me@example.com") == "me@example.com")
        #expect(MailtoStrip.strip("mailto:a@b.com?subject=hi") == nil)
        #expect(MailtoStrip.strip("hello") == nil)
    }

    @Test func alwaysOpenCreatesOrUpdatesDomainRule() {
        let u = URL(string: "https://www.shop.example/x")!
        let c1 = RuleFactory.alwaysOpen(u, in: .browserProfile(bundleID: "com.google.Chrome", profile: "Profile 3"), config: base)
        #expect(c1.rules.count == 1 && c1.rules[0].hosts == ["shop.example"])
        let c2 = RuleFactory.alwaysOpen(u, in: .browser(bundleID: "org.mozilla.firefox"), config: c1)
        #expect(c2.rules.count == 1 && c2.rules[0].destination == .browser(bundleID: "org.mozilla.firefox"))
    }

    @Test func newDestinationsRoundTrip() throws {
        var c = base
        c.rules = [Rule(name: "s", hosts: ["a.com"], destination: .shortcut(name: "Save to Reading List")),
                   Rule(name: "c", hosts: ["b.com"], destination: .copy)]
        c.shownBrowsers = [ShownBrowser(destination: .browser(bundleID: "com.apple.Safari"), key: "s")]
        c.openClipboardInPrimary = Hotkey(key: "o", modifiers: [.control, .option, .command])
        #expect(try Config.decode(c.encoded()) == c)
    }
}

@Suite struct NativeMessagingTests {
    @Test func parsesExtensionRequest() {
        let r = NativeMessaging.parse(Data(#"{"url":"https://a.com/x?y=1","prompt":true}"#.utf8))
        #expect(r == NativeMessaging.Request(urls: [URL(string: "https://a.com/x?y=1")!], prompt: true))
        #expect(NativeMessaging.parse(Data(#"{"url":"javascript:alert(1)"}"#.utf8)) == nil)
        #expect(NativeMessaging.parse(Data("not json".utf8)) == nil)
    }

    @Test func controlURLRoundTrips() {
        let r = NativeMessaging.Request(urls: [URL(string: "https://a.com/x?y=1&z=2")!], prompt: true)
        let cmd = ControlCommand.parse(NativeMessaging.controlURL(for: r, source: "com.google.Chrome"))!
        #expect(cmd.kind == .open && cmd.forcePrompt && cmd.source == "com.google.Chrome")
        #expect(cmd.urls == r.urls)
    }

    @Test func framing() {
        let f = NativeMessaging.frame(Data("{}".utf8))
        #expect(f.count == 6 && f.prefix(4).withUnsafeBytes { $0.loadUnaligned(as: UInt32.self) } == 2)
    }
}
