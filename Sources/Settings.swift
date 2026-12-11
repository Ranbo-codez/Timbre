import AppKit
import Carbon.HIToolbox

/// When Timbre takes the volume keys.
enum VolumeKeyMode: String, Codable, CaseIterable {
    /// Only for outputs macOS can't set the volume of (HDMI and DisplayPort speakers, several outputs at once).
    case automatic
    /// For every output, with Timbre's own volume bar.
    case always
    case off

    var label: String {
        switch self {
        case .automatic: return "Automatic"
        case .always: return "Always"
        case .off: return "Off"
        }
    }

    init(from decoder: Decoder) throws {
        self = VolumeKeyMode(rawValue: (try? decoder.singleValueContainer().decode(String.self)) ?? "") ?? .automatic
    }
}

/// Timbre's own preferences (Timbre › Options › Advanced). Stored as one JSON value in Timbre's defaults;
/// a setting missing from the stored value (for example, one added in a later version) takes its default.
/// The sound itself (equalizer, effects, Spatial Audio) is kept apart, in `SoundSettings`.
struct TimbreSettings: Codable, Equatable {
    // Volume keys
    var volumeKeys = VolumeKeyMode.automatic
    /// Presses from silent to full.
    var keySteps = 16
    var showVolumeHUD = true
    var hudPosition = HUDPosition.bottomCenter

    // Look
    /// How the panel is drawn: today's look, or a past Mac's.
    var panelStyle = PanelStyle.automatic
    /// How the volume bar is drawn.
    var barStyle = BarStyle.automatic
    /// Choosing one look moves the other to the same years.
    var matchStyles = true

    // Updates
    /// Ask GitHub for new versions now and then. Off: Timbre never connects to the internet.
    var checkForUpdates = true
    /// The "Update available" box at the top of the panel.
    var showUpdateNotice = true
    /// Install new versions by themselves, while the Mac isn't being used.
    var autoInstallUpdates = false

    // Menu bar
    var icon = "waveform"
    var showLevelInMenuBar = false
    var shortcut = Shortcut.off
    /// A shortcut that mutes every microphone, from any app.
    var micShortcut = MicShortcut.off
    var micShortcutMode = MicShortcutMode.toggle

    // Sound
    /// Each output keeps its own equalizer, Spatial Audio and effects.
    var soundPerOutput = false

    // Panel
    var showMicrophone = true
    var showSoundControls = true
    /// The apps playing now, each with its own volume.
    var showApps = true
    var showHeadphones = true
    var showPercentages = false
    var showDeviceIcons = true
    var openOnClickedScreen = true
    /// A small notice under the menu bar when Timbre switches to your choice of output or microphone.
    var showSwitchNotices = true

    static let defaults = TimbreSettings()

    /// Picks a panel look; with the looks matched, the bar moves to the same years.
    mutating func choosePanel(_ style: PanelStyle) {
        panelStyle = style
        if matchStyles { barStyle = style.matchingBar }
    }

    /// Picks a bar look; with the looks matched, the panel moves to the same years unless it's already there.
    mutating func chooseBar(_ style: BarStyle) {
        barStyle = style
        let fits = style.matchingPanels.contains(panelStyle) || (style != .automatic && style.matchingPanels.contains(panelStyle.resolved))
        if matchStyles && !fits { panelStyle = style.matchingPanels[0] }
    }
    static let key = "settings"
    static let stepChoices = [8, 16, 32]

    /// The settings in force; Model keeps this in step with what the panel shows.
    static var current = load()

    static func load() -> TimbreSettings {
        guard let data = UserDefaults.standard.data(forKey: key),
              let s = try? JSONDecoder().decode(TimbreSettings.self, from: data) else { return .defaults }
        return s
    }

    func save() {
        if self == .defaults { UserDefaults.standard.removeObject(forKey: Self.key) }
        else { UserDefaults.standard.set(try? JSONEncoder().encode(self), forKey: Self.key) }
    }

    static let icons: [(symbol: String, name: String)] = [
        ("waveform", "Waveform"), ("speaker.wave.2", "Speaker"), ("speaker.wave.2.fill", "Filled speaker"),
        ("hifispeaker", "Hi-fi speaker"), ("headphones", "Headphones"), ("slider.vertical.3", "Sliders"),
    ]
}

extension TimbreSettings {
    init(from decoder: Decoder) throws {
        self.init()
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func read<T: Decodable>(_ key: CodingKeys, _ value: inout T) {
            if let v = try? c.decodeIfPresent(T.self, forKey: key) { value = v }
        }
        read(.volumeKeys, &volumeKeys); read(.keySteps, &keySteps)
        read(.showVolumeHUD, &showVolumeHUD); read(.hudPosition, &hudPosition)
        read(.panelStyle, &panelStyle); read(.barStyle, &barStyle); read(.matchStyles, &matchStyles)
        read(.checkForUpdates, &checkForUpdates); read(.showUpdateNotice, &showUpdateNotice); read(.autoInstallUpdates, &autoInstallUpdates)
        read(.icon, &icon); read(.showLevelInMenuBar, &showLevelInMenuBar); read(.shortcut, &shortcut)
        read(.showMicrophone, &showMicrophone); read(.showSoundControls, &showSoundControls); read(.showHeadphones, &showHeadphones)
        read(.showPercentages, &showPercentages); read(.showDeviceIcons, &showDeviceIcons)
        read(.openOnClickedScreen, &openOnClickedScreen); read(.showSwitchNotices, &showSwitchNotices); read(.showApps, &showApps)
        read(.micShortcut, &micShortcut); read(.micShortcutMode, &micShortcutMode); read(.soundPerOutput, &soundPerOutput)
        // Keep stored values inside the ranges the controls allow.
        if !Self.stepChoices.contains(keySteps) { keySteps = Self.defaults.keySteps }
        if !Self.icons.contains(where: { $0.symbol == icon }) { icon = Self.defaults.icon }
    }
}

/// The sound settings, saved apart from the app's preferences so "Restore Default Settings" never resets your EQ.
enum SoundStore {
    static let key = "sound"

    static func load() -> SoundSettings {
        guard let data = UserDefaults.standard.data(forKey: key),
              let s = try? JSONDecoder().decode(SoundSettings.self, from: data) else { return SoundSettings() }
        return s
    }

    static func save(_ s: SoundSettings) {
        if s == SoundSettings() { UserDefaults.standard.removeObject(forKey: key) }
        else { UserDefaults.standard.set(try? JSONEncoder().encode(s), forKey: key) }
    }

    // Each output's own sound (Options › Sound › Remember for each output), by device ID.
    static let perOutputKey = "soundByOutput"

    static func load(for uid: String) -> SoundSettings? {
        guard let all = UserDefaults.standard.dictionary(forKey: perOutputKey) as? [String: Data], let data = all[uid] else { return nil }
        return try? JSONDecoder().decode(SoundSettings.self, from: data)
    }

    static func save(_ s: SoundSettings, for uid: String) {
        var all = (UserDefaults.standard.dictionary(forKey: perOutputKey) as? [String: Data]) ?? [:]
        all[uid] = try? JSONEncoder().encode(s)
        UserDefaults.standard.set(all, forKey: perOutputKey)
    }
}

/// The shortcut that mutes every microphone.
enum MicShortcut: String, Codable, CaseIterable {
    case off, ctrlOptM, ctrlOptCmdM, ctrlShiftM

    var label: String {
        switch self {
        case .off: return "Off"
        case .ctrlOptM: return "⌃⌥M"
        case .ctrlOptCmdM: return "⌃⌥⌘M"
        case .ctrlShiftM: return "⌃⇧M"
        }
    }

    var combo: (key: Int, modifiers: Int)? {
        switch self {
        case .off: return nil
        case .ctrlOptM: return (kVK_ANSI_M, controlKey | optionKey)
        case .ctrlOptCmdM: return (kVK_ANSI_M, controlKey | optionKey | cmdKey)
        case .ctrlShiftM: return (kVK_ANSI_M, controlKey | shiftKey)
        }
    }

    init(from decoder: Decoder) throws {
        self = MicShortcut(rawValue: (try? decoder.singleValueContainer().decode(String.self)) ?? "") ?? .off
    }
}

/// Press to mute and unmute, or keep the microphones muted and hold the shortcut to talk.
enum MicShortcutMode: String, Codable, CaseIterable {
    case toggle, hold

    var label: String { self == .toggle ? "Press to mute" : "Hold to talk" }

    init(from decoder: Decoder) throws {
        self = MicShortcutMode(rawValue: (try? decoder.singleValueContainer().decode(String.self)) ?? "") ?? .toggle
    }
}

// MARK: - Keyboard shortcut

enum Shortcut: String, Codable, CaseIterable {
    case off, ctrlOptS, ctrlOptCmdS, ctrlOptA

    var label: String {
        switch self {
        case .off: return "Off"
        case .ctrlOptS: return "⌃⌥S"
        case .ctrlOptCmdS: return "⌃⌥⌘S"
        case .ctrlOptA: return "⌃⌥A"
        }
    }

    var combo: (key: Int, modifiers: Int)? {
        switch self {
        case .off: return nil
        case .ctrlOptS: return (kVK_ANSI_S, controlKey | optionKey)
        case .ctrlOptCmdS: return (kVK_ANSI_S, controlKey | optionKey | cmdKey)
        case .ctrlOptA: return (kVK_ANSI_A, controlKey | optionKey)
        }
    }

    init(from decoder: Decoder) throws {
        self = Shortcut(rawValue: (try? decoder.singleValueContainer().decode(String.self)) ?? "") ?? .off
    }
}

/// System-wide shortcuts: one opens the panel, one mutes the microphones. Uses the Carbon hot-key API, which
/// needs no permission and sees only these key combinations.
final class HotKey {
    static let shared = HotKey()
    /// The panel shortcut was pressed.
    var action: (() -> Void)?
    /// The microphone shortcut went down, or came back up.
    var micDown: (() -> Void)?
    var micUp: (() -> Void)?
    private var refs: [UInt32: EventHotKeyRef] = [:]
    private var handlerInstalled = false
    static let signature: OSType = 0x546D_6272   // "Tmbr"
    static let panelID: UInt32 = 1
    static let micID: UInt32 = 2
    /// False when another app already uses the combination.
    private(set) var available = true
    private(set) var micAvailable = true

    func register(_ shortcut: Shortcut) { available = register(id: Self.panelID, shortcut.combo) }
    func registerMic(_ shortcut: MicShortcut) { micAvailable = register(id: Self.micID, shortcut.combo) }

    private func register(id: UInt32, _ combo: (key: Int, modifiers: Int)?) -> Bool {
        if let ref = refs[id] { UnregisterEventHotKey(ref); refs[id] = nil }
        guard let combo else { return true }
        installHandler()
        var ref: EventHotKeyRef?
        let status = RegisterEventHotKey(UInt32(combo.key), UInt32(combo.modifiers), EventHotKeyID(signature: Self.signature, id: id),
                                         GetApplicationEventTarget(), 0, &ref)
        if status == noErr, let ref { refs[id] = ref }
        return status == noErr
    }

    private func installHandler() {
        guard !handlerInstalled else { return }
        var specs = [EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed)),
                     EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyReleased))]
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var id = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                              MemoryLayout<EventHotKeyID>.size, nil, &id)
            guard id.signature == HotKey.signature else { return OSStatus(eventNotHandledErr) }
            let pressed = GetEventKind(event) == UInt32(kEventHotKeyPressed)
            DispatchQueue.main.async {
                let h = HotKey.shared
                switch (id.id, pressed) {
                case (HotKey.panelID, true): h.action?()
                case (HotKey.micID, true): h.micDown?()
                case (HotKey.micID, false): h.micUp?()
                default: break
                }
            }
            return noErr
        }, 2, &specs, nil, nil)
        handlerInstalled = true
    }
}

// MARK: - Menu bar icon

enum MenuBarIcon {
    /// The chosen symbol, with a small dot in the corner while Timbre is processing the sound.
    static func image(symbol: String, marked: Bool) -> NSImage {
        let base = NSImage(systemSymbolName: symbol, accessibilityDescription: "Timbre sound controls")
            ?? NSImage(systemSymbolName: "waveform", accessibilityDescription: "Timbre sound controls")!
        guard marked else { base.isTemplate = true; return base }
        let s = base.size
        let size = NSSize(width: s.width + 3, height: max(s.height, 16))
        let image = NSImage(size: size, flipped: false) { _ in
            base.draw(in: NSRect(x: 0, y: size.height - s.height, width: s.width, height: s.height))
            let dot = NSRect(x: size.width - 6, y: 0, width: 6, height: 6)
            NSGraphicsContext.current?.compositingOperation = .clear
            NSBezierPath(ovalIn: dot.insetBy(dx: -1.5, dy: -1.5)).fill()
            NSGraphicsContext.current?.compositingOperation = .sourceOver
            NSColor.black.setFill()
            NSBezierPath(ovalIn: dot).fill()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Timbre sound controls — sound effects on"
        return image
    }
}
