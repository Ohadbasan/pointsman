import AppKit

if NativeHost.isHostInvocation(CommandLine.arguments) { NativeHost.run() }

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    app.run()
}
