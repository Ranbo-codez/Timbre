import AppKit
import CoreAudio
import Foundation

/// One app that uses sound, with every process that plays for it (Safari's sound comes from a WebKit helper,
/// Chrome's from its renderers). Found through Core Audio's own list of audio processes: nothing is listened to.
struct AudioApp: Identifiable, Equatable {
    /// The app's bundle ID: volumes are remembered by it.
    let id: String
    let name: String
    let pid: pid_t
    var objects: [AudioObjectID]
    var isPlaying: Bool

    static func == (a: AudioApp, b: AudioApp) -> Bool {
        a.id == b.id && a.name == b.name && a.pid == b.pid && a.objects == b.objects && a.isPlaying == b.isPlaying
    }

    var icon: NSImage? {
        if let app = NSRunningApplication(processIdentifier: pid), let icon = app.icon { return icon }
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) { return NSWorkspace.shared.icon(forFile: url.path) }
        return nil
    }
}

enum AppAudio {
    /// The process (usually the app) macOS holds responsible for `pid`: Safari for its WebKit helpers, say.
    private static let responsibleFor: ((pid_t) -> pid_t)? = {
        guard let sym = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "responsibility_get_pid_responsible_for_pid") else { return nil }
        typealias Fn = @convention(c) (pid_t) -> pid_t
        let fn = unsafeBitCast(sym, to: Fn.self)
        return { fn($0) }
    }()

    /// Apps that use sound right now, grouped from Core Audio's process list. Timbre itself and background
    /// services without an app are left out (their sound is still processed, at full volume).
    static func apps() -> [AudioApp] {
        let own = getpid()
        let mine = Bundle.main.bundleIdentifier ?? "com.ranbirdhall.timbre"
        var byApp: [String: AudioApp] = [:]
        for object in CA.array(CA.system, CA.address(kAudioHardwarePropertyProcessObjectList), of: AudioObjectID.self) {
            let pid = CA.value(object, CA.address(kAudioProcessPropertyPID), default: pid_t(-1))
            guard pid > 0, pid != own else { continue }
            let playing = CA.value(object, CA.address(kAudioProcessPropertyIsRunningOutput), default: UInt32(0)) != 0
            guard let owner = owningApp(pid: pid), owner.pid != own, owner.id != mine else { continue }
            if var existing = byApp[owner.id] {
                existing.objects.append(object)
                existing.isPlaying = existing.isPlaying || playing
                byApp[owner.id] = existing
            } else {
                // Some apps put invisible direction marks in their names ("\u{200E}WhatsApp"): drop them.
                let name = String(String.UnicodeScalarView(owner.name.unicodeScalars.filter { $0.properties.generalCategory != .format }))
                byApp[owner.id] = AudioApp(id: owner.id, name: name.isEmpty ? owner.id : name, pid: owner.pid, objects: [object], isPlaying: playing)
            }
        }
        return byApp.values.map { var a = $0; a.objects.sort(); return a }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// The app a process belongs to: itself if it's an app, else the app responsible for it, else its parent's.
    /// A helper app inside another app's bundle (Discord Helper, Zoom's caphost) counts as the outer app.
    private static func owningApp(pid: pid_t) -> (id: String, name: String, pid: pid_t)? {
        func app(_ p: pid_t) -> NSRunningApplication? {
            guard p > 1, let a = NSRunningApplication(processIdentifier: p), a.bundleURL?.pathExtension == "app" else { return nil }
            return a
        }
        let found: NSRunningApplication?
        if let a = app(pid), a.activationPolicy != .prohibited { found = a }
        else if let r = responsibleFor?(pid), r != pid, let a = app(r) { found = a }
        else if let a = app(parent(of: pid)) { found = a }
        else { found = app(pid) }
        guard let found, let url = found.bundleURL else { return nil }
        // The outermost .app in the path is the app you know.
        let parts = url.standardizedFileURL.pathComponents
        if let first = parts.firstIndex(where: { $0.hasSuffix(".app") }), first < parts.count - 1 {
            let outer = URL(fileURLWithPath: NSString.path(withComponents: Array(parts[...first])))
            if let running = NSWorkspace.shared.runningApplications.first(where: { $0.bundleURL?.standardizedFileURL.path == outer.path }),
               let id = running.bundleIdentifier {
                return (id, running.localizedName ?? id, running.processIdentifier)
            }
            if let bundle = Bundle(url: outer), let id = bundle.bundleIdentifier {
                let name = bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String
                    ?? bundle.object(forInfoDictionaryKey: "CFBundleName") as? String ?? outer.deletingPathExtension().lastPathComponent
                return (id, name, found.processIdentifier)
            }
        }
        guard let id = found.bundleIdentifier else { return nil }
        return (id, found.localizedName ?? id, found.processIdentifier)
    }

    private static func parent(of pid: pid_t) -> pid_t {
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size else { return 0 }
        return pid_t(info.pbi_ppid)
    }

    /// Calls `handler` on the main queue when processes start or stop using sound.
    static func watch(_ handler: @escaping () -> Void) {
        var a = CA.address(kAudioHardwarePropertyProcessObjectList)
        AudioObjectAddPropertyListenerBlock(CA.system, &a, DispatchQueue.main) { _, _ in handler() }
    }
}
