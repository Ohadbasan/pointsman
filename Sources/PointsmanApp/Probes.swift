import AppKit
import Darwin
import PointsmanCore

/// Experiment 1: which app did the link come from?
/// Records every candidate signal so the log shows which one is right.
struct SourceProbe {
    var senderPID: Int32?
    var senderBundleID: String?
    /// First ancestor of the sender that is a GUI app (e.g. Terminal for `open URL`).
    var senderAppAncestor: String?
    var frontmostBundleID: String?

    /// Strategy: sender PID's app, else its nearest app ancestor. Frontmost is logged but not used.
    var chosenBundleID: String? { senderBundleID ?? senderAppAncestor }

    var json: [String: Any] {
        ["senderPID": senderPID as Any, "senderBundleID": senderBundleID as Any,
         "senderAppAncestor": senderAppAncestor as Any, "frontmost": frontmostBundleID as Any]
    }

    static func capture(_ event: NSAppleEventDescriptor) -> SourceProbe {
        var p = SourceProbe()
        p.frontmostBundleID = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        if let pid = event.attributeDescriptor(forKeyword: AEKeyword(keySenderPIDAttr))?.int32Value, pid > 0 {
            p.senderPID = pid
            p.senderBundleID = NSRunningApplication(processIdentifier: pid)?.bundleIdentifier
            var cur = parentPID(of: pid)
            while let c = cur, c > 1 {
                if let id = NSRunningApplication(processIdentifier: c)?.bundleIdentifier { p.senderAppAncestor = id; break }
                cur = parentPID(of: c)
            }
        }
        return p
    }

    static func parentPID(of pid: pid_t) -> pid_t? {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        guard sysctl(&mib, 4, &info, &size, nil, 0) == 0, size > 0 else { return nil }
        let ppid = info.kp_eproc.e_ppid
        return ppid > 0 ? ppid : nil
    }
}

/// Experiment 2: was Fn held during the click? Logs both APIs.
struct ModifierProbe {
    var nsEvent: NSEvent.ModifierFlags
    var cgHID: CGEventFlags
    var cgSession: CGEventFlags

    var chosen: Set<Modifier> {
        // Union: if either API saw the key, treat it as held.
        var s = Set<Modifier>()
        if nsEvent.contains(.function) || cgHID.contains(.maskSecondaryFn) { s.insert(.function) }
        if nsEvent.contains(.option) || cgHID.contains(.maskAlternate) { s.insert(.option) }
        if nsEvent.contains(.shift) || cgHID.contains(.maskShift) { s.insert(.shift) }
        if nsEvent.contains(.command) || cgHID.contains(.maskCommand) { s.insert(.command) }
        if nsEvent.contains(.control) || cgHID.contains(.maskControl) { s.insert(.control) }
        return s
    }

    var json: [String: Any] {
        ["nsEvent_fn": nsEvent.contains(.function), "cgHID_fn": cgHID.contains(.maskSecondaryFn),
         "cgSession_fn": cgSession.contains(.maskSecondaryFn),
         "nsEvent_raw": nsEvent.rawValue, "cgHID_raw": cgHID.rawValue, "cgSession_raw": cgSession.rawValue]
    }

    static func capture() -> ModifierProbe {
        ModifierProbe(nsEvent: NSEvent.modifierFlags,
                      cgHID: CGEventSource.flagsState(.hidSystemState),
                      cgSession: CGEventSource.flagsState(.combinedSessionState))
    }
}
