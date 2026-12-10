import SwiftUI
import Carbon

/// A row of mutually exclusive choices, styled like the panel's buttons.
struct ChoiceChips<Value: Hashable>: View {
    let options: [(value: Value, label: String)]
    var symbols = false
    let selected: Value
    let onSelect: (Value) -> Void

    var body: some View {
        HStack(spacing: 5) {
            ForEach(options.indices, id: \.self) { i in
                let option = options[i]
                let on = option.value == selected
                Button { onSelect(option.value) } label: {
                    Group {
                        if symbols { Image(systemName: option.label).font(.system(size: 13)) }
                        else { Text(option.label).font(.system(size: 11, weight: .medium)).lineLimit(1).minimumScaleFactor(0.8) }
                    }
                    .frame(maxWidth: .infinity).frame(height: 26)
                    .foregroundStyle(on ? Color.white : Color.primary)
                    .background(RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(on ? Color.accentColor : Color.primary.opacity(0.08)))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 4)
    }
}

struct SettingSwitch: View {
    let title: String
    var subtitle: String? = nil
    let isOn: Bool
    let onChange: (Bool) -> Void

    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.system(size: 13))
                if let subtitle {
                    Text(subtitle).font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 4)
            PanelSwitch(isOn: isOn) { onChange($0) }
        }
        .padding(.horizontal, 16).padding(.vertical, 5)
    }
}

private struct Caption: View {
    let text: String
    var color: Color = .secondary
    init(_ text: String, color: Color = .secondary) { self.text = text; self.color = color }
    var body: some View {
        Text(text).font(.system(size: 11)).foregroundStyle(color).fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 16).padding(.bottom, 4)
    }
}

private struct Label13: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text).font(.system(size: 13)).padding(.horizontal, 16).padding(.top, 6)
    }
}

/// Options › Advanced Settings.
/// Options › Advanced Settings.
struct AdvancedPage: View {
    @ObservedObject var model: Model

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            DetailHeader(title: "Advanced Settings") { model.page = .options }
            KeySettings(model: model)
            PanelDivider()
            MenuBarSettings(model: model)
            PanelDivider()
            PanelLayoutSettings(model: model)
            if model.settings != .defaults {
                PanelDivider()
                HoverRow(action: { model.updateSettings { $0 = .defaults } }) {
                    Text("Restore Default Settings").font(.system(size: 13))
                }
                Caption("Your equalizer, Spatial Audio and effects stay as they are.")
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
                            Text("Position").font(.system(size: 13))
                            Text(s.hudPosition.label).font(.system(size: 11)).foregroundStyle(.secondary)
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
                .fill(on ? Color.accentColor : Color.primary.opacity(0.28))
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
        }
    }
}
