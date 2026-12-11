import AppKit

let arguments = CommandLine.arguments
func argument(after flag: String) -> String? {
    guard let i = arguments.firstIndex(of: flag), i + 1 < arguments.count else { return nil }
    return arguments[i + 1]
}

_ = NSApplication.shared
setvbuf(stdout, nil, _IOLBF, 0)   // test output line by line, even into a pipe
// Tests put your settings back just before they exit: make sure that last write reaches the disk.
atexit { CFPreferencesAppSynchronize(kCFPreferencesCurrentApplication) }

if arguments.contains("--selftest") { DevTools.report(); exit(0) }
if arguments.contains("--selftest-sound") { DevTools.soundTest(); exit(0) }
if arguments.contains("--selftest-live") { DevTools.liveTest(); exit(0) }
if arguments.contains("--selftest-engine") { DevTools.engineTest(); exit(0) }
if arguments.contains("--selftest-updates") { MainActor.assumeIsolated { DevTools.updatesTest() }; exit(0) }
if let dir = argument(after: "--selftest-menubar") { DevTools.menuBarTest(dir: dir); exit(0) }
if arguments.contains("--post-toggle") {
    DistributedNotificationCenter.default().postNotificationName(.init("com.ranbirdhall.timbre.toggle"), object: nil, deliverImmediately: true)
    exit(0)
}
if arguments.contains("--make-release-key") { DevTools.makeReleaseKey(); exit(0) }
if let path = argument(after: "--sign-update") { exit(DevTools.signUpdate(path) ? 0 : 1) }
if let path = argument(after: "--snapshot") {
    let page = argument(after: path).flatMap { $0.hasPrefix("--") ? nil : $0 } ?? "main"
    MainActor.assumeIsolated { DevTools.snapshot(to: path, page: page, demo: arguments.contains("--demo")) }
    exit(0)
}
if arguments.contains("--list-apps") { for a in AppAudio.apps() { print(a.id, "·", a.name, "· processes:", a.objects.count, a.isPlaying ? "· playing" : "") }; exit(0) }
if arguments.contains("--selftest-mics") { DevTools.micTest(); exit(0) }
if arguments.contains("--selftest-pro") { DevTools.proTest(); exit(0) }
if arguments.contains("--selftest-apps") { DevTools.appsTest(); exit(0) }
if arguments.contains("--selftest-priority") { MainActor.assumeIsolated { DevTools.priorityTest() }; exit(0) }
if arguments.contains("--selftest-panel-looks") { MainActor.assumeIsolated { DevTools.panelLooksTest() }; exit(0) }
if arguments.contains("--selftest-bars") { MainActor.assumeIsolated { DevTools.barsTest() }; exit(0) }
if let dir = argument(after: "--render-looks") { MainActor.assumeIsolated { DevTools.renderLooks(dir: dir) }; exit(0) }
if let dir = argument(after: "--marketing") { MainActor.assumeIsolated { Marketing.render(to: dir) }; exit(0) }
if let dir = argument(after: "--icon") { DevTools.writeIconset(to: dir); exit(0) }

let delegate = AppDelegate()
NSApplication.shared.delegate = delegate
NSApplication.shared.setActivationPolicy(.accessory)
NSApplication.shared.run()
