import AppKit
import CryptoKit
import Security

// Updates: Timbre asks GitHub for this repository's releases, and can install any of them, newer or older.
//
// Nothing is installed unless it passes Timbre's own check first: every release must carry a signature
// (Timbre.dmg.sig) made with Timbre's release key, whose public half is below. The app inside must then be Timbre,
// be the version it claims, and have an intact code signature, before it replaces the running copy.

/// A version number such as 1.3.0, compared part by part (1.10 is newer than 1.9; 1.3 equals 1.3.0).
struct Version: Comparable, Hashable, CustomStringConvertible {
    let parts: [Int]

    init?(_ text: String) {
        var t = text.trimmingCharacters(in: .whitespaces)
        if t.first == "v" || t.first == "V" { t.removeFirst() }
        let p = t.split(separator: ".", omittingEmptySubsequences: false).map { Int($0) }
        guard (1...4).contains(p.count), p.allSatisfy({ ($0 ?? -1) >= 0 }) else { return nil }
        parts = p.map { $0 ?? 0 }
    }

    private var trimmed: [Int] {
        var p = parts
        while p.count > 1, p.last == 0 { p.removeLast() }
        return p
    }

    static func < (a: Version, b: Version) -> Bool {
        for i in 0..<max(a.parts.count, b.parts.count) {
            let x = i < a.parts.count ? a.parts[i] : 0, y = i < b.parts.count ? b.parts[i] : 0
            if x != y { return x < y }
        }
        return false
    }
    static func == (a: Version, b: Version) -> Bool { a.trimmed == b.trimmed }
    func hash(into h: inout Hasher) { h.combine(trimmed) }

    var description: String { parts.map(String.init).joined(separator: ".") }

    static var current: Version {
        Version(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "") ?? Version("0")!
    }
}

/// One release on GitHub.
struct Release: Identifiable, Equatable {
    struct Asset: Equatable {
        let url: URL
        let size: Int
        /// GitHub's own "sha256:…" for the file (shown, not relied on).
        let digest: String?
    }
    let version: Version
    let title: String
    let notes: String
    let published: Date?
    let page: URL?
    let dmg: Asset
    let signature: Asset?

    var id: String { version.description }
    /// Versions before signing began can't update themselves.
    var canUpdateItself: Bool { version >= UpdateTrust.firstSigned }
    /// Whether Timbre has a way to check this release before installing it.
    var isCheckable: Bool { UpdateTrust.pinned[version.description] != nil || (canUpdateItself && signature != nil) }
}

enum ReleaseFeed {
    static let repository = "Ranbo-codez/Timbre"
    static let api = URL(string: "https://api.github.com/repos/\(repository)/releases?per_page=100")!
    static let page = URL(string: "https://github.com/\(repository)/releases")!

    private struct GHRelease: Decodable {
        let tag_name: String
        let name: String?
        let body: String?
        let draft: Bool?
        let prerelease: Bool?
        let published_at: String?
        let html_url: String?
        let assets: [GHAsset]?
    }
    private struct GHAsset: Decodable {
        let name: String
        let size: Int?
        let browser_download_url: String
        let digest: String?
    }

    /// Only this repository's own release downloads are accepted (file URLs only in the self-test).
    static func isAllowed(_ url: URL, allowFiles: Bool) -> Bool {
        if allowFiles && url.isFileURL { return true }
        return url.scheme == "https" && url.host == "github.com"
            && url.path.hasPrefix("/\(repository)/releases/download/")
    }

    /// Published releases with a Timbre.dmg, newest first. Drafts and pre-releases are left out.
    static func parse(_ data: Data, allowFiles: Bool = false) -> [Release]? {
        guard let list = try? JSONDecoder().decode([GHRelease].self, from: data) else { return nil }
        let dates = ISO8601DateFormatter()
        func asset(_ r: GHRelease, _ name: String) -> Release.Asset? {
            guard let a = r.assets?.first(where: { $0.name == name }), let url = URL(string: a.browser_download_url),
                  isAllowed(url, allowFiles: allowFiles) else { return nil }
            return Release.Asset(url: url, size: a.size ?? 0, digest: a.digest)
        }
        let releases = list.compactMap { r -> Release? in
            guard r.draft != true, r.prerelease != true, let version = Version(r.tag_name), let dmg = asset(r, "Timbre.dmg") else { return nil }
            return Release(version: version, title: r.name ?? "Timbre \(version)", notes: r.body ?? "",
                           published: r.published_at.flatMap { dates.date(from: $0) },
                           page: r.html_url.flatMap(URL.init(string:)), dmg: dmg, signature: asset(r, "Timbre.dmg.sig"))
        }
        var seen = Set<Version>()
        return releases.sorted { $0.version > $1.version }.filter { seen.insert($0.version).inserted }
    }
}

enum UpdateTrust {
    /// The public half of Timbre's release key (Ed25519, raw, base64). Every release is signed with the
    /// private half, which never leaves the release Mac's keychain.
    static let releaseKeyBase64 = "YCLYD1zLqUdffmHPIvL5i8y8HGTZ8grT3AVBoJ/SCh4="
    static var releaseKey: Curve25519.Signing.PublicKey? {
        Data(base64Encoded: releaseKeyBase64).flatMap { try? Curve25519.Signing.PublicKey(rawRepresentation: $0) }
    }
    static let firstSigned = Version("1.0.0")!

    /// SHA-256 of releases made before signing began. Timbre has signed every release, so there are none;
    /// the list stays so the check reads the same as in Timbre's sibling apps.
    static let pinned: [String: String] = [:]

    static func sha256(_ data: Data) -> String { SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() }

    /// nil when the DMG is the genuine one for `version`, otherwise why it isn't.
    static func problem(dmg: Data, version: Version, signature: Data?, key: Curve25519.Signing.PublicKey?) -> String? {
        if let pin = pinned[version.description] {
            return sha256(dmg) == pin ? nil : "The download doesn't match Timbre \(version) exactly."
        }
        guard version >= firstSigned else { return "Timbre \(version) has no record to check it against." }
        guard let key else { return "This copy of Timbre has no release key to check updates with." }
        guard let signature, let raw = Data(base64Encoded: String(decoding: signature, as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)) else { return "Timbre \(version) isn't signed." }
        return key.isValidSignature(raw, for: dmg) ? nil : "Timbre \(version) isn't signed with Timbre's release key."
    }
}

/// Checks for releases, and downloads, checks and installs one.
final class Updater {
    static let shared = Updater()

    enum Phase: Equatable {
        case idle, checking, downloading(Double), verifying, installing, restarting
        case failed(String)
        var isBusy: Bool {
            switch self {
            case .checking, .downloading, .verifying, .installing, .restarting: return true
            default: return false
            }
        }
    }

    private(set) var releases: [Release] = []
    private(set) var lastCheck: Date? = UserDefaults.standard.object(forKey: "update.lastCheck") as? Date
    private(set) var phase: Phase = .idle { didSet { onChange?() } }
    /// Which release the current download or install is for.
    private(set) var working: Version?
    var onChange: (() -> Void)?

    // Overridden only by the self-test.
    var feed = ReleaseFeed.api
    var key = UpdateTrust.releaseKey
    var allowFiles = false
    var persist = true

    private let queue = DispatchQueue(label: "timbre.update", qos: .userInitiated)
    private var progressObservation: NSKeyValueObservation?

    private lazy var session: URLSession = {
        let c = URLSessionConfiguration.ephemeral   // no cookies, no cache on disk
        c.httpAdditionalHeaders = ["User-Agent": "Timbre/\(Version.current)", "Accept": "application/vnd.github+json"]
        c.timeoutIntervalForRequest = 30
        return URLSession(configuration: c)
    }()

    var current: Version { Version.current }

    /// The newest release that's newer than this copy and can be checked.
    var available: Release? { releases.first { $0.version > current && $0.isCheckable } }

    // MARK: Checking

    func check(_ done: ((Bool) -> Void)? = nil) {
        guard !phase.isBusy else { done?(false); return }
        phase = .checking
        session.dataTask(with: feed) { [weak self] data, response, error in
            let ok = (response as? HTTPURLResponse).map { (200..<300).contains($0.statusCode) } ?? (self?.allowFiles == true)
            let parsed = ok ? data.flatMap { ReleaseFeed.parse($0, allowFiles: self?.allowFiles == true) } : nil
            DispatchQueue.main.async {
                guard let self else { return }
                if let parsed {
                    self.releases = parsed
                    self.lastCheck = Date()
                    if self.persist { UserDefaults.standard.set(self.lastCheck, forKey: "update.lastCheck") }
                    self.phase = .idle
                } else {
                    let status = (response as? HTTPURLResponse)?.statusCode
                    self.phase = .failed(error != nil ? "Couldn't reach GitHub. Check your connection and try again."
                                         : status == 403 ? "GitHub is limiting requests right now. Try again in a while."
                                         : "GitHub's answer couldn't be read.")
                }
                done?(parsed != nil)
            }
        }.resume()
    }

    // MARK: Installing

    enum InstallError: Error, Equatable { case failed(String) }

    /// Downloads, checks and installs `release` in place of the app at `app`. With `relaunch`, Timbre quits and the
    /// new copy opens; otherwise (the self-test) the swap runs at once and `done` reports the result.
    func install(_ release: Release, over app: URL = Bundle.main.bundleURL, relaunch: Bool = true,
                 done: ((Result<Void, InstallError>) -> Void)? = nil) {
        guard !phase.isBusy else { return }
        func fail(_ message: String) {
            DispatchQueue.main.async {
                self.phase = .failed(message)
                self.working = nil
                done?(.failure(.failed(message)))
            }
        }
        if let reason = Self.cantReplace(app) { working = nil; phase = .failed(reason); done?(.failure(.failed(reason))); return }
        working = release.version
        phase = .downloading(0)
        let folder = Self.downloads.appendingPathComponent(release.version.description, isDirectory: true)
        try? FileManager.default.removeItem(at: folder)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

        download(release.dmg.url, to: folder.appendingPathComponent("Timbre.dmg"), progress: true) { [weak self] dmgFile in
            guard let self else { return }
            guard let dmgFile else { return fail("The download didn't finish. Check your connection and try again.") }
            let needsSignature = UpdateTrust.pinned[release.version.description] == nil
            let next: (URL?) -> Void = { sigFile in
                DispatchQueue.main.async { self.phase = .verifying }
                self.queue.async {
                    guard let dmg = try? Data(contentsOf: dmgFile) else { return fail("The download couldn't be read.") }
                    let sig = sigFile.flatMap { try? Data(contentsOf: $0) }
                    if let problem = UpdateTrust.problem(dmg: dmg, version: release.version, signature: sig, key: self.key) {
                        try? FileManager.default.removeItem(at: folder)
                        return fail(problem + " Nothing was installed.")
                    }
                    DispatchQueue.main.async { self.phase = .installing }
                    switch Self.stage(dmgFile, version: release.version, beside: app) {
                    case .failure(.failed(let message)):
                        try? FileManager.default.removeItem(at: folder)
                        fail(message + " Nothing was installed.")
                    case .success(let staged):
                        try? FileManager.default.removeItem(at: folder)
                        DispatchQueue.main.async { self.swap(staged, into: app, relaunch: relaunch, done: done) }
                    }
                }
            }
            if needsSignature, let sigURL = release.signature?.url {
                self.download(sigURL, to: folder.appendingPathComponent("Timbre.dmg.sig"), progress: false) { next($0) }
            } else {
                next(nil)
            }
        }
    }

    private func download(_ url: URL, to file: URL, progress: Bool, _ done: @escaping (URL?) -> Void) {
        guard ReleaseFeed.isAllowed(url, allowFiles: allowFiles) else { done(nil); return }
        let task = session.downloadTask(with: url) { [weak self] temp, response, _ in
            self?.progressObservation = nil
            let ok = (response as? HTTPURLResponse).map { (200..<300).contains($0.statusCode) } ?? url.isFileURL
            guard ok, let temp, (try? FileManager.default.moveItem(at: temp, to: file)) != nil else { done(nil); return }
            done(file)
        }
        if progress {
            progressObservation = task.progress.observe(\.fractionCompleted) { [weak self] p, _ in
                let f = p.fractionCompleted
                DispatchQueue.main.async {
                    guard let self, case .downloading = self.phase else { return }
                    self.phase = .downloading(f)
                }
            }
        }
        task.resume()
    }

    /// Where downloads wait while they're checked; removed straight after.
    static var downloads: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("com.ranbirdhall.timbre/Updates", isDirectory: true)
    }

    /// Why Timbre can't replace the app at `app`, or nil if it can.
    static func cantReplace(_ app: URL) -> String? {
        let path = app.path
        guard path.hasSuffix(".app") else { return "Timbre isn't running from an app bundle." }
        if path.contains("/AppTranslocation/") || path.hasPrefix("/Volumes/") {
            return "Move Timbre to your Applications folder first, then try again."
        }
        let parent = app.deletingLastPathComponent().path
        guard FileManager.default.isWritableFile(atPath: parent) else {
            return "Timbre can't write to \(parent). Download the update from GitHub instead."
        }
        return nil
    }

    /// Mounts the DMG, checks the app inside and copies it next to the current one. Returns the copy.
    static func stage(_ dmg: URL, version: Version, beside app: URL) -> Result<URL, InstallError> {
        let mount = FileManager.default.temporaryDirectory.appendingPathComponent("timbre-update-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: mount, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: mount) }
        guard run("/usr/bin/hdiutil", ["attach", "-nobrowse", "-readonly", "-noautoopen", "-mountpoint", mount.path, dmg.path]) else {
            return .failure(.failed("The update's disk image wouldn't open."))
        }
        defer {
            if !run("/usr/bin/hdiutil", ["detach", "-quiet", mount.path]) { _ = run("/usr/bin/hdiutil", ["detach", "-quiet", "-force", mount.path]) }
        }
        let inside = mount.appendingPathComponent("Timbre.app")
        if let problem = checkApp(inside, version: version) { return .failure(.failed(problem)) }
        let staged = app.deletingLastPathComponent().appendingPathComponent(".Timbre-\(version)-update.app")
        try? FileManager.default.removeItem(at: staged)
        guard run("/usr/bin/ditto", [inside.path, staged.path]) else {
            try? FileManager.default.removeItem(at: staged)
            return .failure(.failed("The new version couldn't be copied."))
        }
        if let problem = checkApp(staged, version: version) {
            try? FileManager.default.removeItem(at: staged)
            return .failure(.failed(problem))
        }
        return .success(staged)
    }

    /// nil when `app` is Timbre, at `version`, with an intact code signature.
    static func checkApp(_ app: URL, version: Version) -> String? {
        guard let info = NSDictionary(contentsOf: app.appendingPathComponent("Contents/Info.plist")) else {
            return "The update doesn't contain Timbre."
        }
        guard info["CFBundleIdentifier"] as? String == "com.ranbirdhall.timbre" else { return "The update contains a different app." }
        guard let v = (info["CFBundleShortVersionString"] as? String).flatMap(Version.init), v == version else {
            return "The update contains a different version than it says."
        }
        var code: SecStaticCode?
        guard SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess, let code,
              SecStaticCodeCheckValidity(code, SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSStrictValidate), nil) == errSecSuccess else {
            return "The new version's code signature is damaged."
        }
        return nil
    }

    /// Swaps the staged copy into place. The shell script waits for `pid` to exit (so a running app is never
    /// replaced under itself), moves the old copy aside, moves the new one in, puts the old one back if that
    /// fails, and opens the result.
    static let swapScript = """
        pid="$1"; new="$2"; target="$3"; old="$4"; relaunch="$5"
        i=0
        if [ "$pid" != 0 ]; then while kill -0 "$pid" 2>/dev/null && [ $i -lt 300 ]; do sleep 0.1; i=$((i+1)); done; fi
        rm -rf "$old"
        if mv "$target" "$old"; then
          if mv "$new" "$target"; then rm -rf "$old"; else mv "$old" "$target"; rm -rf "$new"; fi
        else
          rm -rf "$new"
        fi
        [ "$relaunch" = 1 ] && /usr/bin/open "$target"
        exit 0
        """

    private func swap(_ staged: URL, into app: URL, relaunch: Bool, done: ((Result<Void, InstallError>) -> Void)?) {
        let old = app.deletingLastPathComponent().appendingPathComponent(".Timbre-\(current)-previous.app")
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        let waitFor = relaunch ? ProcessInfo.processInfo.processIdentifier : 0
        p.arguments = ["-c", Self.swapScript, "timbre-update", "\(waitFor)", staged.path, app.path, old.path, relaunch ? "1" : "0"]
        p.standardInput = FileHandle.nullDevice
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch {
            try? FileManager.default.removeItem(at: staged)
            phase = .failed("The installer couldn't start. Nothing was installed.")
            working = nil
            done?(.failure(.failed("installer didn't start")))
            return
        }
        if relaunch {
            phase = .restarting
            // Quit the way a reinstall does: without releasing the lid-closed hold, which the new copy picks up.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { VolumeKeys.shared.stop(); Engine.shared.stop(); exit(0) }
        } else {
            p.waitUntilExit()
            working = nil
            phase = .idle
            done?(.success(()))
        }
    }

    @discardableResult
    static func run(_ tool: String, _ args: [String]) -> Bool {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: tool)
        p.arguments = args
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return false }
        p.waitUntilExit()
        return p.terminationStatus == 0
    }

    /// A release list read from a local file instead of GitHub (`defaults write com.ranbirdhall.timbre
    /// update.testFeed <path>`), for trying an update before it's published. The same checks apply: everything it
    /// lists must still be signed with Timbre's release key or match a recorded SHA-256. The Updates page says so.
    private(set) var isTestFeed = false
    func useTestFeedIfSet() {
        guard let path = UserDefaults.standard.string(forKey: "update.testFeed"), FileManager.default.fileExists(atPath: path) else { return }
        feed = URL(fileURLWithPath: path)
        allowFiles = true
        persist = false
        isTestFeed = true
    }

    /// For the self-test: use a different feed and key, and stay out of Timbre's real preferences.
    func useForTesting(feed: URL, key: Curve25519.Signing.PublicKey?) {
        self.feed = feed
        self.key = key
        allowFiles = true
        persist = false
        releases = []
        phase = .idle
    }
}
