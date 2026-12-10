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

    // Panel
    var showMicrophone = true
    var showSoundControls = true
    var showHeadphones = true
    var showPercentages = false
    var showDeviceIcons = true
    var openOnClickedScreen = true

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
        read(.openOnClickedScreen, &openOnClickedScreen)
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

/// A system-wide shortcut that opens the panel. Uses the Carbon hot-key API, which needs no permission.
final class HotKey {
    static let shared = HotKey()
    var action: (() -> Void)?
    private var ref: EventHotKeyRef?
    private var handlerInstalled = false
    static let signature: OSType = 0x546D_6272   // "Tmbr"
    /// False when another app already uses the combination.
    private(set) var available = true

    func register(_ shortcut: Shortcut) {
        if let ref { UnregisterEventHotKey(ref); self.ref = nil }
        available = true
        guard let combo = shortcut.combo else { return }
        if !handlerInstalled {
            var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
                var id = EventHotKeyID()
                GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                                  MemoryLayout<EventHotKeyID>.size, nil, &id)
                guard id.signature == HotKey.signature else { return OSStatus(eventNotHandledErr) }
                DispatchQueue.main.async { HotKey.shared.action?() }
                return noErr
            }, 1, &spec, nil, nil)
            handlerInstalled = true
        }
        let id = EventHotKeyID(signature: Self.signature, id: 1)
        let status = RegisterEventHotKey(UInt32(combo.key), UInt32(combo.modifiers), id, GetApplicationEventTarget(), 0, &ref)
        available = status == noErr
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
