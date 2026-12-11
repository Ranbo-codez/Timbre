import SwiftUI
import Carbon

/// A row of mutually exclusive choices: separate chips today and in the classic looks, the era's segmented
/// control in Aqua, Leopard, Yosemite and Big Sur.
struct ChoiceChips<Value: Hashable>: View {
    let options: [(value: Value, label: String)]
    var symbols = false
    let selected: Value
    let onSelect: (Value) -> Void
    @Environment(\.theme) private var theme

    var body: some View {
        Group {
            switch theme.style {
            case .aqua, .leopard, .yosemite, .bigSur: segmented
            default: separate
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 4)
    }

    @ViewBuilder private func label(_ i: Int, small: Bool = false) -> some View {
        if symbols { Image(systemName: options[i].label).tfont(13) }
        else { Text(options[i].label).tfont(11, .medium).lineLimit(1).minimumScaleFactor(0.8) }
    }

    private var separate: some View {
        HStack(spacing: 5) {
            ForEach(options.indices, id: \.self) { i in
                let on = options[i].value == selected
                Button { onSelect(options[i].value) } label: {
                    label(i)
                        .frame(maxWidth: .infinity).frame(height: theme.isClassic ? 22 : 26)
                        .foregroundStyle(chipInk(on))
                        .background(chipFace(on))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func chipInk(_ on: Bool) -> Color {
        switch theme.style {
        case .macintosh: return on ? .white : .black
        case .platinum: return .black
        default: return on ? .white : .primary
        }
    }

    @ViewBuilder private func chipFace(_ on: Bool) -> some View {
        switch theme.style {
        case .macintosh, .platinum:
            ButtonFace(theme: theme, pressed: on)
        default:
            RoundedRectangle(cornerRadius: 7, style: .continuous).fill(on ? Color.accentColor : Color.primary.opacity(0.08))
        }
    }

    private var segmented: some View {
        let radius: CGFloat = theme.style == .aqua ? 11 : theme.style == .bigSur ? 6 : 4
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        let height: CGFloat = theme.style == .bigSur ? 24 : 22
        return HStack(spacing: 0) {
            ForEach(options.indices, id: \.self) { i in
                let on = options[i].value == selected
                Button { onSelect(options[i].value) } label: {
                    label(i)
                        .frame(maxWidth: .infinity).frame(height: height)
                        .foregroundStyle(segmentInk(on))
                        .background(segmentFill(on))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                if i < options.count - 1 && theme.style != .bigSur {
                    Rectangle().fill(segmentLine).frame(width: 1, height: height)
                }
            }
        }
        .background(segmentBase)
        .clipShape(shape)
        .overlay(shape.strokeBorder(segmentBorder, lineWidth: theme.style == .yosemite ? 0.5 : 1))
    }

    private var segmentLine: Color {
        switch theme.style {
        case .aqua: return Color(hex: 0x8C8C8C)
        case .leopard: return Color(hex: 0x9A9A9A)
        default: return Color.primary.opacity(0.15)
        }
    }

    private var segmentBorder: Color {
        switch theme.style {
        case .aqua: return Color(hex: 0x8C8C8C)
        case .leopard: return Color(hex: 0x8E8E8E)
        case .yosemite: return Color.black.opacity(theme.dark ? 0 : 0.18)
        default: return .clear
        }
    }

    private func segmentInk(_ on: Bool) -> Color {
        switch theme.style {
        case .aqua: return .black
        case .leopard: return on ? .white : .black
        case .yosemite: return on ? .white : .primary
        default: return .primary
        }
    }

    @ViewBuilder private var segmentBase: some View {
        switch theme.style {
        case .aqua: Gel(shape: Rectangle(), tint: .pearl)
        case .leopard: LinearGradient(colors: [.white, Color(hex: 0xE4E4E4)], startPoint: .top, endPoint: .bottom)
        case .yosemite: theme.dark ? Color.white.opacity(0.2) : Color.white
        default: Color.primary.opacity(0.07)
        }
    }

    @ViewBuilder private func segmentFill(_ on: Bool) -> some View {
        if on {
            switch theme.style {
            case .aqua: Gel(shape: Rectangle(), tint: .blue)
            case .leopard: LinearGradient(colors: [Color(hex: 0x8B8B8B), Color(hex: 0x5C5C5C)], startPoint: .top, endPoint: .bottom)
            case .yosemite: Palette.yosemiteBlue
            default:
                RoundedRectangle(cornerRadius: 5, style: .continuous).fill(theme.dark ? Color.white.opacity(0.28) : Color.white)
                    .shadow(color: .black.opacity(0.15), radius: 1, y: 0.5)
                    .padding(2)
            }
        }
    }
}

/// An on/off setting: a switch at the right today, a check box before the title in the older looks.
struct SettingSwitch: View {
    let title: String
    var subtitle: String? = nil
    let isOn: Bool
    let onChange: (Bool) -> Void
    @Environment(\.theme) private var theme

    var body: some View {
        if theme.usesCheckboxes {
            Button { onChange(!isOn) } label: {
                HStack(alignment: .top, spacing: 7) {
                    Checkbox(theme: theme, isOn: isOn).padding(.top, 2)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(title).tfont(13)
                        if let subtitle {
                            Text(subtitle).tfont(11).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(.isToggle)
            .accessibilityValue(isOn ? "On" : "Off")
            .padding(.horizontal, 16).padding(.vertical, 5)
        } else {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).tfont(13)
                    if let subtitle {
                        Text(subtitle).tfont(11).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 4)
                PanelSwitch(isOn: isOn) { onChange($0) }
            }
            .padding(.horizontal, 16).padding(.vertical, 5)
        }
    }
}

private struct Caption: View {
    let text: String
    var color: Color = .secondary
    init(_ text: String, color: Color = .secondary) { self.text = text; self.color = color }
    var body: some View {
        Text(text).tfont(11).foregroundStyle(color).fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 16).padding(.bottom, 4)
    }
}

private struct Label13: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text).tfont(13).padding(.horizontal, 16).padding(.top, 6)
    }
}

/// Options › Advanced Settings.
struct AdvancedPage: View {
    @ObservedObject var model: Model

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            DetailHeader(title: "Advanced Settings") { model.page = .options }
            LookSettings(model: model)
            PanelDivider()
            KeySettings(model: model)
            PanelDivider()
            MenuBarSettings(model: model)
            PanelDivider()
            PanelLayoutSettings(model: model)
            if model.settings != .defaults {
                PanelDivider()
                HoverRow(action: { model.updateSettings { $0 = .defaults } }) {
                    Text("Restore Default Settings").tfont(13)
                }
                Caption("Your equalizer, Spatial Audio and effects stay as they are.")
            }
        }
    }
}

/// Options › Advanced › Look: how the panel and the volume bar are drawn.
struct LookSettings: View {
    @ObservedObject var model: Model

    var body: some View {
        let s = model.settings
        VStack(alignment: .leading, spacing: 0) {
            SectionTitle(text: "Look")
            HeaderRow(title: "Panel", subtitle: s.panelStyle.summary) { model.page = .panelLook }
            HeaderRow(title: "Volume bar", subtitle: s.barStyle.summary) { model.page = .barLook }
            SettingSwitch(title: "Keep them matched", subtitle: "Choosing one look moves the other to the same years",
                          isOn: s.matchStyles) { v in
                model.updateSettings {
                    $0.matchStyles = v
                    if v { $0.barStyle = $0.panelStyle.matchingBar }
                }
            }
        }
    }
}

/// Options › Advanced › Look › Panel.
struct PanelLookPage: View {
    @ObservedObject var model: Model

    var body: some View {
        let s = model.settings
        VStack(alignment: .leading, spacing: 0) {
            DetailHeader(title: "Panel Look") { model.page = .advanced }
            ForEach(PanelStyle.allCases) { style in
                CheckRow(title: style.name, subtitle: style.era, checked: s.panelStyle == style) {
                    model.updateSettings { $0.choosePanel(style) }
                }
            }
            PanelDivider()
            SettingSwitch(title: "Keep the volume bar matched",
                          subtitle: s.matchStyles ? "Bar: \(s.barStyle.name)" : "The bar keeps its own look",
                          isOn: s.matchStyles) { v in
                model.updateSettings {
                    $0.matchStyles = v
                    if v { $0.barStyle = $0.panelStyle.matchingBar }
                }
            }
        }
    }
}

/// Options › Advanced › Look › Volume bar. Choosing one shows it for a moment.
struct BarLookPage: View {
    @ObservedObject var model: Model

    var body: some View {
        let s = model.settings
        VStack(alignment: .leading, spacing: 0) {
            DetailHeader(title: "Volume Bar Look") { model.page = .advanced }
            ForEach(BarStyle.allCases) { style in
                CheckRow(title: style.name, subtitle: style.era, checked: s.barStyle == style) {
                    model.updateSettings { $0.chooseBar(style) }
                    model.onPreviewHUD?()
                }
            }
            PanelDivider()
            SettingSwitch(title: "Keep the panel matched",
                          subtitle: s.matchStyles ? "Panel: \(s.panelStyle.name)" : "The panel keeps its own look",
                          isOn: s.matchStyles) { v in
                model.updateSettings {
                    $0.matchStyles = v
                    if v { $0.barStyle = $0.panelStyle.matchingBar }
                }
            }
            if !s.showVolumeHUD {
                Text("The volume bar is turned off in Volume Keys.").tfont(11).foregroundStyle(.secondary)
                    .padding(.horizontal, 16).padding(.top, 4)
            }
        }
    }
}

struct KeySettings: View {
    @ObservedObject var model: Model

    var body: some View {
        let s = model.settings
        VStack(alignment: .leading, spacing: 0) {
            SectionTitle(text: "Volume Keys")
            ChoiceChips(options: VolumeKeyMode.allCases.map { ($0, $0.label) }, selected: s.volumeKeys) { v in
                model.updateSettings { $0.volumeKeys = v }
            }
            Caption(modeText(s.volumeKeys))
            if s.volumeKeys != .off && !model.accessibilityTrusted {
                HStack(spacing: 8) {
                    Caption("Timbre needs Accessibility permission to take the volume keys from macOS. It receives only the volume and mute keys, never what you type.", color: .orange)
                }
                Button("Allow in Accessibility Settings…") { Accessibility.requestTrust(); Accessibility.openSettings() }
                    .buttonStyle(PillButtonStyle())
                    .padding(.horizontal, 16).padding(.bottom, 6)
            }
            if s.volumeKeys != .off {
                Label13("Steps from silent to full")
                ChoiceChips(options: TimbreSettings.stepChoices.map { ($0, "\($0)") }, selected: s.keySteps) { v in
                    model.updateSettings { $0.keySteps = v }
                }
                Caption("Hold ⌥⇧ for quarter steps. ⌥ with a volume key opens Sound settings.")
                SettingSwitch(title: "Show the volume bar", isOn: s.showVolumeHUD) { v in
                    model.updateSettings { $0.showVolumeHUD = v }
                }
                if s.showVolumeHUD {
                    HStack(alignment: .top, spacing: 12) {
                        PositionPicker(selected: s.hudPosition) { v in
                            model.updateSettings { $0.hudPosition = v }
                            model.onPreviewHUD?()
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Position").tfont(13)
                            Text(s.hudPosition.label).tfont(11).foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 16).padding(.vertical, 4)
                }
            }
        }
    }

    private func modeText(_ mode: VolumeKeyMode) -> String {
        switch mode {
        case .automatic: return "For outputs macOS can't set the volume of, like a monitor's or TV's speakers over HDMI or DisplayPort. macOS handles the rest."
        case .always: return "Timbre handles the volume keys for every output and shows its own bar."
        case .off: return "The volume keys always go to macOS."
        }
    }
}

struct PositionPicker: View {
    let selected: HUDPosition
    let onSelect: (HUDPosition) -> Void
    @Environment(\.theme) private var theme
    static let size = CGSize(width: 136, height: 84)

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 9, style: .continuous)
        VStack(spacing: 0) {
            Rectangle().fill(Color.primary.opacity(0.14)).frame(height: 7)   // the menu bar
            VStack(spacing: 0) {
                ForEach(0..<3, id: \.self) { row in
                    HStack(spacing: 0) {
                        ForEach(0..<3, id: \.self) { column in
                            spot(HUDPosition.at(row: row, column: column))
                        }
                    }
                }
            }
            .padding(4)
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .background(Color.primary.opacity(0.06))
        .clipShape(shape)
        .overlay(shape.strokeBorder(Color.primary.opacity(0.22), lineWidth: 1))
    }

    private func spot(_ p: HUDPosition) -> some View {
        let on = p == selected
        let align = Alignment(horizontal: [.leading, .center, .trailing][p.column], vertical: [.top, .center, .bottom][p.row])
        return Button { onSelect(p) } label: {
            Capsule()
                .fill(on ? theme.accent : Color.primary.opacity(0.28))
                .frame(width: on ? 34 : 14, height: on ? 8 : 4)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: align)
                .padding(3)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(p.label)
        .accessibilityLabel(p.label)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}


struct MenuBarSettings: View {
    @ObservedObject var model: Model

    var body: some View {
        let s = model.settings
        VStack(alignment: .leading, spacing: 0) {
            SectionTitle(text: "Menu Bar")
            ChoiceChips(options: TimbreSettings.icons.map { ($0.symbol, $0.symbol) }, symbols: true, selected: s.icon) { v in
                model.updateSettings { $0.icon = v }
            }
            SettingSwitch(title: "Show volume", subtitle: "The output's volume next to the icon",
                          isOn: s.showLevelInMenuBar) { v in model.updateSettings { $0.showLevelInMenuBar = v } }
            Label13("Keyboard shortcut")
            ChoiceChips(options: Shortcut.allCases.map { ($0, $0.label) }, selected: s.shortcut) { v in
                model.updateSettings { $0.shortcut = v }
            }
            if s.shortcut != .off && !model.shortcutAvailable {
                Caption("Another app already uses \(s.shortcut.label). Pick a different one.", color: .orange)
            } else {
                Caption(s.shortcut == .off ? "Opens and closes Timbre from any app." : "Press \(s.shortcut.label) in any app to open or close Timbre.")
            }
            MicShortcutSettings(model: model)
        }
    }
}

/// The shortcut that mutes every microphone, from any app.
struct MicShortcutSettings: View {
    @ObservedObject var model: Model

    var body: some View {
        let s = model.settings
        VStack(alignment: .leading, spacing: 0) {
            Label13("Mute microphones")
            ChoiceChips(options: MicShortcut.allCases.map { ($0, $0.label) }, selected: s.micShortcut) { v in
                model.updateSettings { $0.micShortcut = v }
            }
            if s.micShortcut != .off {
                ChoiceChips(options: MicShortcutMode.allCases.map { ($0, $0.label) }, selected: s.micShortcutMode) { v in
                    model.updateSettings { $0.micShortcutMode = v }
                }
            }
            if s.micShortcut != .off && !model.micShortcutAvailable {
                Caption("Another app already uses \(s.micShortcut.label). Pick a different one.", color: .orange)
            } else if s.micShortcut == .off {
                Caption("Mutes every microphone at once, in every app, with one shortcut.")
            } else if s.micShortcutMode == .toggle {
                Caption("Press \(s.micShortcut.label) in any app to mute every microphone, and again to unmute. The menu bar icon shows when they're muted.")
            } else {
                Caption("Your microphones stay muted. Hold \(s.micShortcut.label) while you talk, like a walkie-talkie.")
            }
        }
    }
}

struct PanelLayoutSettings: View {
    @ObservedObject var model: Model

    var body: some View {
        let s = model.settings
        VStack(alignment: .leading, spacing: 0) {
            SectionTitle(text: "Panel")
            SettingSwitch(title: "Sound", subtitle: "Equalizer, Spatial Audio and Boost buttons", isOn: s.showSoundControls) { v in
                model.updateSettings { $0.showSoundControls = v }
            }
            SettingSwitch(title: "Apps", subtitle: "The apps playing now, each with its own volume", isOn: s.showApps) { v in
                model.updateSettings { $0.showApps = v }
            }
            SettingSwitch(title: "AirPods and Beats", subtitle: "Battery and noise control, when they're connected", isOn: s.showHeadphones) { v in
                model.updateSettings { $0.showHeadphones = v }
            }
            SettingSwitch(title: "Microphone", isOn: s.showMicrophone) { v in model.updateSettings { $0.showMicrophone = v } }
            SettingSwitch(title: "Device icons", isOn: s.showDeviceIcons) { v in model.updateSettings { $0.showDeviceIcons = v } }
            SettingSwitch(title: "Percentages", subtitle: "Next to the volume sliders", isOn: s.showPercentages) { v in
                model.updateSettings { $0.showPercentages = v }
            }
            SettingSwitch(title: "Open on the screen you clicked", subtitle: "Otherwise Timbre opens on the main display",
                          isOn: s.openOnClickedScreen) { v in model.updateSettings { $0.openOnClickedScreen = v } }
            SettingSwitch(title: "Notice when Timbre switches", subtitle: "A small note under the menu bar when Timbre puts back your choice of output or microphone",
                          isOn: s.showSwitchNotices) { v in model.updateSettings { $0.showSwitchNotices = v } }
        }
    }
}
