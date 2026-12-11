import SwiftUI

// MARK: - Building blocks

/// Hover state kept in an ObservableObject: @State is a compiler macro in this SDK and the
/// Command Line Tools don't ship the SwiftUI macro plugin.
final class HoverState: ObservableObject { @Published var on = false }


/// The panel's slider. Today's look is the Control Center slider (thin track, blue fill, white capsule knob);
/// the other looks draw their own era's track and knob.
struct PanelSlider: View {
    var value: Double
    var onChange: (Double) -> Void
    var tint: Color = .accentColor
    var leading = "speaker.fill"
    var trailing = "speaker.wave.3.fill"
    /// Makes the leading icon a button (the speaker mutes).
    var onLeadingTap: (() -> Void)? = nil
    var compact = false
    @Environment(\.theme) private var theme

    private var knob: CGSize {
        switch theme.style {
        case .macintosh: return CGSize(width: 9, height: 14)
        case .platinum: return CGSize(width: 11, height: 16)
        case .aqua: return CGSize(width: 17, height: 17)
        case .leopard: return CGSize(width: 16, height: 16)
        case .yosemite: return CGSize(width: 19, height: 19)
        case .bigSur: return CGSize(width: 22, height: 22)
        default: return compact ? CGSize(width: 30, height: 19) : CGSize(width: 38, height: 24)
        }
    }
    private var rowHeight: CGFloat { theme.style == .glass ? knob.height : (compact ? 20 : 24) }

    var body: some View {
        Group {
            if theme.style == .bigSur { bigSur } else { standard }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityValue("\(Int((value * 100).rounded())) percent")
        .accessibilityAdjustableAction { d in
            onChange(min(max(value + (d == .increment ? 0.0625 : -0.0625), 0), 1))
        }
    }

    private var standard: some View {
        HStack(spacing: 10) {
            if !leading.isEmpty {
                if let onLeadingTap {
                    Button(action: onLeadingTap) {
                        Image(systemName: leading).tfont(12).foregroundStyle(.secondary).frame(width: 16, height: 20).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Mute")
                } else {
                    Image(systemName: leading).tfont(12).foregroundStyle(.secondary).frame(width: 16)
                }
            }
            GeometryReader { geo in
                let travel = max(geo.size.width - knob.width, 1)
                let x = knob.width / 2 + travel * min(max(value, 0), 1)
                ZStack(alignment: .leading) {
                    track(fillTo: x)
                    knobView.offset(x: x - knob.width / 2)
                }
                .frame(height: rowHeight)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0).onChanged { g in
                    onChange(min(max((g.location.x - knob.width / 2) / travel, 0), 1))
                })
            }
            .frame(height: rowHeight)
            if !trailing.isEmpty {
                Image(systemName: trailing).tfont(15).foregroundStyle(.secondary).frame(width: 18)
            }
        }
    }

    @ViewBuilder private func track(fillTo x: CGFloat) -> some View {
        switch theme.style {
        case .macintosh:
            // A framed scale filled with the black-and-white Mac's grey up to the knob.
            ZStack(alignment: .leading) {
                Rectangle().fill(Color.white)
                if tint != .clear { Dither().frame(width: max(x - 1, 0)).padding(.vertical, 1).padding(.leading, 1) }
                Rectangle().strokeBorder(Color.black, lineWidth: 1)
            }
            .frame(height: 8)
        case .platinum:
            // A groove pressed into the platinum.
            ZStack {
                Rectangle().fill(Color(hex: 0xBBBBBB))
                Bevel(raised: false, light: .white, dark: Color(hex: 0x666666))
            }
            .frame(height: 6)
        case .aqua:
            Capsule().fill(LinearGradient(colors: [Color(hex: 0x9C9C9C), Color(hex: 0xD6D6D6), Color(hex: 0xF2F2F2)],
                                          startPoint: .top, endPoint: .bottom))
                .overlay(Capsule().stroke(Color(hex: 0x7C7C7C), lineWidth: 1))
                .frame(height: 6)
        case .leopard:
            Capsule().fill(LinearGradient(colors: [Color(hex: 0xA6A6A6), Color(hex: 0xD8D8D8)], startPoint: .top, endPoint: .bottom))
                .overlay(Capsule().stroke(Color(hex: 0x8A8A8A), lineWidth: 0.5))
                .frame(height: 5)
        case .yosemite:
            Capsule().fill(theme.dark ? Color.white.opacity(0.25) : Color(white: 0.78)).frame(height: 3)
        default:
            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(0.16)).frame(height: compact ? 4 : 6)
                Capsule().fill(tint).frame(width: x, height: compact ? 4 : 6)
            }
        }
    }

    @ViewBuilder private var knobView: some View {
        let size = knob
        switch theme.style {
        case .macintosh:
            Rectangle().fill(Color.white).overlay(Rectangle().strokeBorder(Color.black, lineWidth: 1))
                .frame(width: size.width, height: size.height)
        case .platinum:
            ZStack {
                PlatinumThumb().fill(Palette.platinum)
                PlatinumThumb().stroke(Color.white, lineWidth: 1).padding(1.5)
                PlatinumThumb().stroke(Color.black, lineWidth: 1)
            }
            .frame(width: size.width, height: size.height)
        case .aqua:
            Gel(shape: Circle(), tint: .blue).frame(width: size.width, height: size.height)
                .shadow(color: .black.opacity(0.25), radius: 1, y: 1)
        case .leopard:
            Circle().fill(LinearGradient(colors: [Color.white, Color(hex: 0xDADADA)], startPoint: .top, endPoint: .bottom))
                .overlay(Circle().stroke(Color(hex: 0x8A8A8A), lineWidth: 1))
                .frame(width: size.width, height: size.height)
                .shadow(color: .black.opacity(0.15), radius: 1, y: 1)
        case .yosemite:
            Circle().fill(theme.dark ? Color(white: 0.8) : .white)
                .overlay(Circle().strokeBorder(Color.black.opacity(0.18), lineWidth: 0.5))
                .frame(width: size.width, height: size.height)
                .shadow(color: .black.opacity(0.25), radius: 1, y: 0.5)
        default:
            Capsule().fill(Color.white).frame(width: size.width, height: size.height)
                .shadow(color: .black.opacity(0.28), radius: 2, y: 1)
        }
    }

    /// Big Sur's Control Center slider: a tall track with the symbol inside it, filled white up to a round knob.
    /// The symbol still mutes when it's tapped.
    private var bigSur: some View {
        GeometryReader { geo in
            let h: CGFloat = compact ? 18 : 22
            let travel = max(geo.size.width - h, 1)
            let x = h / 2 + travel * min(max(value, 0), 1)
            ZStack(alignment: .leading) {
                Capsule().fill(theme.dark ? Color.white.opacity(0.14) : Color.black.opacity(0.08))
                Capsule().fill(tint == .clear ? Color.clear : Color.white).frame(width: x + h / 2)
                if !leading.isEmpty {
                    Image(systemName: leading).tfont(11, .semibold).foregroundStyle(Color(white: 0.45)).frame(width: h)
                }
                Circle().fill(Color.white).frame(width: h, height: h)
                    .shadow(color: .black.opacity(0.3), radius: 1.5, y: 0.5)
                    .offset(x: x - h / 2)
            }
            .frame(height: h)
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { g in
                    // A press on the symbol is a mute tap, not a drag to zero.
                    if onLeadingTap != nil, !leading.isEmpty, g.startLocation.x < h, abs(g.translation.width) < 3 { return }
                    onChange(min(max((g.location.x - h / 2) / travel, 0), 1))
                }
                .onEnded { g in
                    if let onLeadingTap, !leading.isEmpty, g.startLocation.x < h, abs(g.translation.width) < 3 { onLeadingTap() }
                })
        }
        .frame(height: compact ? 20 : 24)
    }
}

/// Mac OS 8–9's slider thumb: a block with a point at the bottom.
struct PlatinumThumb: Shape {
    func path(in r: CGRect) -> Path {
        Path { p in
            p.move(to: CGPoint(x: r.minX, y: r.minY)); p.addLine(to: CGPoint(x: r.maxX, y: r.minY))
            p.addLine(to: CGPoint(x: r.maxX, y: r.maxY - r.width / 2)); p.addLine(to: CGPoint(x: r.midX, y: r.maxY))
            p.addLine(to: CGPoint(x: r.minX, y: r.maxY - r.width / 2)); p.closeSubpath()
        }
    }
}

/// White text on a highlighted menu row.
private struct HighlightInk: ViewModifier {
    let on: Bool
    func body(content: Content) -> some View {
        if on { content.foregroundStyle(Color.white, Color.white.opacity(0.85)) } else { content }
    }
}

/// A full-width row with a hover highlight, used for headers and list items. Older looks highlight it the way
/// their menus did: the whole width in the selection colour, with white text.
struct HoverRow<Content: View>: View {
    var action: () -> Void
    @ViewBuilder var content: () -> Content
    @StateObject private var hover = HoverState()
    @Environment(\.theme) private var theme

    var body: some View {
        let menu = theme.menuSelection
        let outer: CGFloat = menu ? 0 : (theme.style == .bigSur ? 5 : 6)
        Button(action: action) {
            content()
                .padding(.horizontal, 16 - outer)
                .padding(.vertical, 6)
                .frame(maxWidth: .infinity, alignment: .leading)
                .modifier(HighlightInk(on: hover.on && (menu || theme.style == .bigSur)))
                .background { if hover.on { HoverHighlight(theme: theme).padding(.horizontal, theme.isClassic ? 1 : 0) } }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover.on = $0 }
        .padding(.horizontal, outer)
    }
}

struct HeaderRow: View {
    let title: String
    var subtitle: String?
    var chevron = true
    var trailing: String? = nil
    var action: () -> Void
    @Environment(\.theme) private var theme

    var body: some View {
        HoverRow(action: action) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).tfont(13, .bold).lineLimit(1)
                    if let subtitle {
                        Text(subtitle).tfont(11).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                Spacer(minLength: 8)
                if let trailing {
                    Text(trailing).tfont(11, .medium, mono: true).foregroundStyle(.secondary)
                }
                if chevron {
                    if [.macintosh, .platinum, .aqua, .leopard].contains(theme.style) {
                        // The submenu triangle of the time.
                        Image(systemName: "arrowtriangle.right.fill").font(.system(size: 8)).foregroundStyle(.primary)
                    } else {
                        Image(systemName: "chevron.right").tfont(12, .semibold).foregroundStyle(.secondary)
                    }
                }
            }
        }
    }
}

enum ToggleStyleKind { case accent, white }

/// The round buttons in the panel (noise control, Equalizer, Spatial Audio, …).
struct RoundToggle: View {
    let title: String
    let symbol: String
    let isOn: Bool
    var style: ToggleStyleKind = .accent
    var status: String?
    var enabled = true
    var busy = false
    let action: () -> Void
    @StateObject private var hover = HoverState()
    @Environment(\.theme) private var theme

    var body: some View {
        Button(action: action) {
            VStack(spacing: 5) {
                ZStack {
                    ToggleFace(theme: theme, isOn: isOn, white: style == .white, hovered: hover.on)
                    if busy {
                        Spinner(size: 16)
                    } else {
                        Image(systemName: symbol).tfont(16, .medium)
                            .foregroundStyle(ToggleFace.iconColor(theme, isOn: isOn, white: style == .white))
                    }
                }
                VStack(spacing: 0) {
                    Text(title).tfont(11.5, .semibold).lineLimit(2).minimumScaleFactor(0.85)
                        .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                    Text(status ?? (isOn ? "On" : "Off")).tfont(11).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
            .opacity(enabled ? 1 : 0.4)
        }
        .buttonStyle(.plain)
        .disabled(!enabled || busy)
        .onHover { hover.on = $0 }
    }
}

/// An on/off control drawn in SwiftUI (matches the panel, and renders in snapshots): a switch in today's look,
/// a check box in the looks from before switches.
struct PanelSwitch: View {
    let isOn: Bool
    let action: (Bool) -> Void
    @Environment(\.theme) private var theme

    var body: some View {
        Button { action(!isOn) } label: {
            if theme.usesCheckboxes {
                Checkbox(theme: theme, isOn: isOn).frame(width: 20, height: 20).contentShape(Rectangle())
            } else {
                ZStack(alignment: isOn ? .trailing : .leading) {
                    Capsule().fill(isOn ? Color.accentColor : Color.primary.opacity(0.2))
                    Circle().fill(Color.white)
                        .shadow(color: .black.opacity(0.25), radius: 1.5, y: 0.5)
                        .padding(2)
                }
                .frame(width: 36, height: 21)
                .animation(.easeOut(duration: 0.15), value: isOn)
            }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(.isToggle)
        .accessibilityValue(isOn ? "On" : "Off")
    }
}

/// A small button in the panel's style (a capsule today; the era's push button otherwise).
struct PillButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { PillButtonBody(configuration: configuration) }
}

private struct PillButtonBody: View {
    let configuration: ButtonStyleConfiguration
    @Environment(\.theme) private var theme
    var body: some View {
        let pressed = configuration.isPressed
        configuration.label
            .tfont(11.5, .semibold)
            .foregroundStyle(theme.style == .glass ? Color.primary : ButtonFace.ink(theme, prominent: false, pressed: pressed))
            .padding(.horizontal, 12).padding(.vertical, 5)
            .background {
                if theme.style == .glass { Capsule().fill(Color.primary.opacity(pressed ? 0.22 : 0.13)) }
                else { ButtonFace(theme: theme, pressed: pressed) }
            }
    }
}

/// A choice button in a grid (the equalizer presets): a chip today, the era's push button otherwise.
struct ChipButton: View {
    let title: String
    let on: Bool
    let action: () -> Void
    @Environment(\.theme) private var theme

    var body: some View {
        Button(action: action) {
            Text(title).tfont(11, .medium).lineLimit(1).minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity).frame(height: theme.style == .glass ? 26 : 22)
                .foregroundStyle(ink)
                .background(face)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private var ink: Color {
        switch theme.style {
        case .glass: return on ? .white : .primary
        case .macintosh, .platinum: return ButtonFace.ink(theme, prominent: false, pressed: on)
        case .aqua: return .black
        default: return ButtonFace.ink(theme, prominent: on, pressed: false)
        }
    }

    @ViewBuilder private var face: some View {
        switch theme.style {
        case .glass:
            RoundedRectangle(cornerRadius: 7, style: .continuous).fill(on ? Color.accentColor : Color.primary.opacity(0.08))
        case .macintosh, .platinum:
            ButtonFace(theme: theme, pressed: on)
        default:
            ButtonFace(theme: theme, prominent: on)
        }
    }
}

/// A small activity indicator drawn in SwiftUI.
struct Spinner: View {
    var size: CGFloat = 14
    @StateObject private var clock = SpinnerClock()
    var body: some View {
        Circle()
            .trim(from: 0.12, to: 0.88)
            .stroke(Color.primary.opacity(0.7), style: StrokeStyle(lineWidth: size / 7, lineCap: .round))
            .frame(width: size, height: size)
            .rotationEffect(.degrees(clock.angle))
    }
}

final class SpinnerClock: ObservableObject {
    @Published var angle = 0.0
    private var timer: Timer?
    init() {
        timer = Timer.scheduledTimer(withTimeInterval: 1.0 / 30, repeats: true) { [weak self] _ in self?.angle += 12 }
    }
    deinit { timer?.invalidate() }
}

/// A line between groups, drawn as the era's menu separator.
struct PanelDivider: View {
    @Environment(\.theme) private var theme
    var body: some View {
        switch theme.style {
        case .macintosh:
            Dither().frame(height: 1).padding(.horizontal, 1).padding(.vertical, 6)
        case .platinum:
            VStack(spacing: 0) {
                Rectangle().fill(Palette.platinumEngrave).frame(height: 1)
                Rectangle().fill(Color.white).frame(height: 1)
            }
            .padding(.horizontal, 2).padding(.vertical, 5)
        case .aqua, .leopard:
            Rectangle().fill(Color(hex: 0xDADADA)).frame(height: 1).padding(.vertical, 6)
        case .yosemite:
            Rectangle().fill(Color.primary.opacity(0.1)).frame(height: 1).padding(.vertical, 6)
        default:
            Rectangle().fill(Color.primary.opacity(0.12)).frame(height: 1).padding(.horizontal, 16).padding(.vertical, 6)
        }
    }
}

struct SectionTitle: View {
    let text: String
    @Environment(\.theme) private var theme
    var body: some View {
        Text(text).tfont(11, .semibold).foregroundStyle(theme.isClassic ? theme.ink : .secondary)
            .padding(.horizontal, 16).padding(.top, 6).padding(.bottom, 2)
    }
}

/// The tick of a chosen menu item, in the era's style.
struct MenuCheck: View {
    let checked: Bool
    @Environment(\.theme) private var theme
    var body: some View {
        if [.macintosh, .platinum, .aqua, .leopard].contains(theme.style) {
            Text("✓").tfont(13).opacity(checked ? 1 : 0)        // the menu check of the time, in its font
        } else {
            Image(systemName: "checkmark").tfont(11, .bold).opacity(checked ? 1 : 0)
        }
    }
}

struct CheckRow: View {
    let title: String
    var subtitle: String?
    let checked: Bool
    var busy = false
    let action: () -> Void

    var body: some View {
        HoverRow(action: action) {
            HStack(spacing: 8) {
                Group {
                    if busy { Spinner(size: 10) } else { MenuCheck(checked: checked) }
                }
                .frame(width: 14)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).tfont(13).lineLimit(1)
                    if let subtitle { Text(subtitle).tfont(11).foregroundStyle(.secondary).lineLimit(2) }
                }
                Spacer(minLength: 0)
            }
        }
    }
}

struct DetailHeader: View {
    let title: String
    let back: () -> Void
    @Environment(\.theme) private var theme

    var body: some View {
        HStack(spacing: 6) {
            Button(action: back) {
                if theme.style == .glass || theme.style == .bigSur {
                    Image(systemName: "chevron.left").tfont(12, .bold)
                        .frame(width: 26, height: 26)
                        .background(Circle().fill(Color.primary.opacity(0.1)))
                } else {
                    Image(systemName: "arrowtriangle.left.fill").font(.system(size: 8))
                        .foregroundStyle(ButtonFace.ink(theme, prominent: false, pressed: false))
                        .frame(width: 28, height: 20)
                        .background(ButtonFace(theme: theme))
                        .padding(.trailing, 2)
                }
            }
            .buttonStyle(.plain)
            Text(title).tfont(13, .bold).lineLimit(1)
            Spacer()
        }
        .padding(.horizontal, 14).padding(.top, 4).padding(.bottom, 4)
    }
}

/// A fixed-height scrolling list so long lists don't make the panel taller than the screen.
struct BoundedList<Content: View>: View {
    let rows: Int
    var rowHeight: CGFloat = 30
    var maxHeight: CGFloat = 300
    var scrolls = true
    @ViewBuilder var content: () -> Content
    var body: some View {
        let h = min(CGFloat(rows) * rowHeight, maxHeight)
        if scrolls && CGFloat(rows) * rowHeight > maxHeight {
            ScrollView { VStack(alignment: .leading, spacing: 0) { content() } }.frame(height: h)
        } else {
            VStack(alignment: .leading, spacing: 0) { content() }
        }
    }
}

/// A device's icon in a circle: blue when it's the one in use, like Control Center's sound menu. The older looks
/// draw the era's button face behind it.
struct DeviceIcon: View {
    let symbol: String
    let active: Bool
    var size: CGFloat = 28
    @Environment(\.theme) private var theme

    var body: some View {
        ZStack {
            if theme.style == .glass {
                Circle().fill(active ? Color.accentColor : Color.primary.opacity(0.11)).frame(width: size, height: size)
            } else {
                ToggleFace(theme: theme, isOn: active, size: size)
            }
            Image(systemName: symbol)
                .tfont(size * 0.46, .medium)
                .foregroundStyle(theme.style == .glass ? (active ? Color.white : Color.primary.opacity(0.8))
                                 : ToggleFace.iconColor(theme, isOn: active, white: false))
        }
    }
}

/// A round tick at the end of an output row: tick several to play to all of them at once. The looks from before
/// switches use their check box.
struct GroupTick: View {
    let on: Bool
    let action: () -> Void
    @StateObject private var hover = HoverState()
    @Environment(\.theme) private var theme

    var body: some View {
        Button(action: action) {
            Group {
                if theme.usesCheckboxes {
                    Checkbox(theme: theme, isOn: on)
                } else {
                    ZStack {
                        Circle().strokeBorder(Color.primary.opacity(on ? 0 : (hover.on ? 0.55 : 0.32)), lineWidth: 1.2)
                            .background(Circle().fill(on ? Color.accentColor : Color.clear))
                        if on { Image(systemName: "checkmark").font(.system(size: 9, weight: .bold)).foregroundStyle(.white) }
                    }
                    .frame(width: 18, height: 18)
                }
            }
            .frame(width: 30, height: 30)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover.on = $0 }
        .help(on ? "Stop playing here (when more than one is ticked)" : "Play here too")
        .accessibilityLabel("Play on this output too")
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

struct DeviceRow: View {
    let device: AudioDevice
    let active: Bool
    var subtitle: String?
    var showIcon = true
    var tick: (on: Bool, action: () -> Void)?
    let action: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            HoverRow(action: action) {
                HStack(spacing: 9) {
                    if showIcon { DeviceIcon(symbol: device.symbol, active: active) }
                    else { MenuCheck(checked: active).frame(width: 14) }
                    VStack(alignment: .leading, spacing: 1) {
                        Text(device.name).tfont(13).lineLimit(1)
                        if let subtitle { Text(subtitle).tfont(11).foregroundStyle(.secondary).lineLimit(1) }
                    }
                    Spacer(minLength: 0)
                }
                .padding(.vertical, showIcon ? -2 : 0)
            }
            if let tick {
                GroupTick(on: tick.on, action: tick.action).padding(.leading, -36).padding(.trailing, 10)
            }
        }
        .accessibilityAddTraits(active ? .isSelected : [])
    }
}

/// A labelled slider for one setting, with its value on the right (Bass Boost, Balance, …).
struct ValueSlider: View {
    let title: String
    let value: Double
    let range: ClosedRange<Double>
    let text: String
    var tint: Color = .accentColor
    let onChange: (Double) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(title).tfont(13)
                Spacer()
                Text(text).tfont(11, .medium, mono: true).foregroundStyle(.secondary)
            }
            PanelSlider(value: (value - range.lowerBound) / (range.upperBound - range.lowerBound),
                        onChange: { onChange(range.lowerBound + $0 * (range.upperBound - range.lowerBound)) },
                        tint: tint, leading: "", trailing: "", compact: true)
        }
        .padding(.horizontal, 16).padding(.vertical, 4)
    }
}

struct Note: View {
    let text: String
    var color: Color = .secondary
    init(_ text: String, color: Color = .secondary) { self.text = text; self.color = color }
    var body: some View {
        Text(text).tfont(11).foregroundStyle(color).fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 16).padding(.vertical, 3)
    }
}

/// Battery levels for AirPods: left, right and case (or one level for single-piece headphones).
struct BatteryStrip: View {
    let info: HeadphoneInfo

    var body: some View {
        HStack(spacing: 14) {
            if let l = info.batteryLeft { cell("L", symbol: leftSymbol, level: l) }
            if let r = info.batteryRight { cell("R", symbol: rightSymbol, level: r) }
            if let c = info.batteryCase { cell("Case", symbol: caseSymbol, level: c) }
            if info.batteryLeft == nil && info.batteryRight == nil, let s = info.batterySingle { cell(nil, symbol: "headphones", level: s) }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16).padding(.vertical, 2)
    }

    private var kind: AudioDevice.Kind { info.model?.kind ?? .airPods }
    private var leftSymbol: String { kind == .airPodsPro ? "airpodpro.left" : kind == .beats ? "beats.earphones" : "airpod.left" }
    private var rightSymbol: String { kind == .airPodsPro ? "airpodpro.right" : kind == .beats ? "beats.earphones" : "airpod.right" }
    private var caseSymbol: String { kind == .airPodsPro ? "airpodspro.chargingcase.wireless.fill" : "airpods.chargingcase.fill" }

    private func cell(_ label: String?, symbol: String, level: Int) -> some View {
        HStack(spacing: 5) {
            Image(systemName: symbol).tfont(13).foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 0) {
                Text("\(level)%").tfont(12, .semibold, mono: true)
                    .foregroundStyle(level <= 20 ? Color.red : Color.primary)
                if let label { Text(label).tfont(9.5).foregroundStyle(.secondary) }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(label ?? "Battery") \(level) percent")
    }
}

/// The equalizer's response, drawn from the same filters the engine runs.
struct EQCurve: View {
    let sections: [Biquad]
    let on: Bool
    @Environment(\.theme) private var theme

    var body: some View {
        GeometryReader { g in
            let points = EQ.curve(sections, points: 120)
            let w = g.size.width, h = g.size.height
            let y = { (db: Double) -> CGFloat in h / 2 - CGFloat(db / 15) * (h / 2) }
            let x = { (f: Double) -> CGFloat in CGFloat(log10(f / 20) / 3) * w }
            let accent = theme.accent
            ZStack {
                // 0 dB line and octave guides
                Path { p in p.move(to: CGPoint(x: 0, y: h / 2)); p.addLine(to: CGPoint(x: w, y: h / 2)) }
                    .stroke(Color.primary.opacity(0.18), lineWidth: 1)
                ForEach(EQ.frequencies.indices, id: \.self) { i in
                    Path { p in let gx = x(EQ.frequencies[i]); p.move(to: CGPoint(x: gx, y: 0)); p.addLine(to: CGPoint(x: gx, y: h)) }
                        .stroke(Color.primary.opacity(0.06), lineWidth: 1)
                }
                let line = Path { p in
                    for (i, pt) in points.enumerated() {
                        let q = CGPoint(x: x(pt.f), y: y(on ? pt.db : 0))
                        if i == 0 { p.move(to: q) } else { p.addLine(to: q) }
                    }
                }
                let fill = Path { p in
                    p.move(to: CGPoint(x: 0, y: h / 2))
                    for pt in points { p.addLine(to: CGPoint(x: x(pt.f), y: y(on ? pt.db : 0))) }
                    p.addLine(to: CGPoint(x: w, y: h / 2))
                    p.closeSubpath()
                }
                if theme.style == .macintosh {
                    // One-bit: a dithered fill and a one-point line.
                    Dither().mask(fill.fill(Color.black))
                    line.stroke(Color.black, lineWidth: 1)
                } else {
                    fill.fill(LinearGradient(colors: [accent.opacity(0.32), accent.opacity(0.04)], startPoint: .top, endPoint: .bottom))
                    line.stroke(on ? accent : Color.secondary, style: StrokeStyle(lineWidth: theme.isClassic ? 1.5 : 2, lineCap: .round, lineJoin: .round))
                }
            }
        }
        .accessibilityHidden(true)
    }
}

/// One equalizer band: a vertical slider from −12 to +12 dB, drawn in the chosen look.
struct BandSlider: View {
    let gain: Double
    let label: String
    let onChange: (Double) -> Void
    @Environment(\.theme) private var theme

    /// The knob's size, upright.
    private var knob: CGSize {
        switch theme.style {
        case .macintosh: return CGSize(width: 14, height: 9)
        case .platinum: return CGSize(width: 16, height: 11)
        case .aqua: return CGSize(width: 15, height: 15)
        case .leopard: return CGSize(width: 14, height: 14)
        default: return CGSize(width: 14, height: 14)
        }
    }

    var body: some View {
        VStack(spacing: 4) {
            Text(gain == 0 ? "0" : String(format: "%+.0f", gain)).tfont(9.5, .medium, mono: true)
                .foregroundStyle(.secondary).frame(height: 12)
            GeometryReader { g in
                let h = g.size.height
                let travel = h - knob.height
                let pos = CGFloat((gain - EQ.range.lowerBound) / (EQ.range.upperBound - EQ.range.lowerBound))
                let yKnob = knob.height / 2 + travel * (1 - pos)
                let mid = knob.height / 2 + travel / 2
                ZStack(alignment: .top) {
                    track(height: h)
                    fill(from: mid, to: yKnob)
                    knobView.offset(y: yKnob - knob.height / 2)
                }
                .frame(maxWidth: .infinity)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0).onChanged { v in
                    let p = 1 - min(max((v.location.y - knob.height / 2) / travel, 0), 1)
                    onChange(EQ.range.lowerBound + Double(p) * (EQ.range.upperBound - EQ.range.lowerBound))
                })
                .onTapGesture(count: 2) { onChange(0) }
            }
            Text(label).tfont(9.5, .medium).foregroundStyle(.secondary)
        }
        .frame(width: 26)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(label) hertz")
        .accessibilityValue(String(format: "%+.1f decibels", gain))
        .accessibilityAdjustableAction { d in onChange(gain + (d == .increment ? 1 : -1)) }
    }

    @ViewBuilder private func track(height h: CGFloat) -> some View {
        switch theme.style {
        case .macintosh:
            Rectangle().fill(Color.white).overlay(Rectangle().strokeBorder(Color.black, lineWidth: 1)).frame(width: 6, height: h)
        case .platinum:
            ZStack { Rectangle().fill(Color(hex: 0xBBBBBB)); Bevel(raised: false, light: .white, dark: Color(hex: 0x666666)) }
                .frame(width: 6, height: h)
        case .aqua:
            Capsule().fill(LinearGradient(colors: [Color(hex: 0x9C9C9C), Color(hex: 0xD6D6D6), Color(hex: 0xF2F2F2)],
                                          startPoint: .leading, endPoint: .trailing))
                .overlay(Capsule().stroke(Color(hex: 0x7C7C7C), lineWidth: 1)).frame(width: 6, height: h)
        case .leopard:
            Capsule().fill(LinearGradient(colors: [Color(hex: 0xA6A6A6), Color(hex: 0xD8D8D8)], startPoint: .leading, endPoint: .trailing))
                .overlay(Capsule().stroke(Color(hex: 0x8A8A8A), lineWidth: 0.5)).frame(width: 5, height: h)
        case .yosemite:
            Capsule().fill(theme.dark ? Color.white.opacity(0.25) : Color(white: 0.78)).frame(width: 3, height: h)
        default:
            Capsule().fill(Color.primary.opacity(0.14)).frame(width: 4, height: h)
        }
    }

    /// From the 0 dB line to the knob, in the looks that fill their sliders.
    @ViewBuilder private func fill(from mid: CGFloat, to y: CGFloat) -> some View {
        switch theme.style {
        case .macintosh:
            Dither().frame(width: 4, height: abs(y - mid)).offset(y: min(y, mid))
        case .glass, .bigSur:
            Capsule().fill(Color.accentColor).frame(width: 4, height: abs(y - mid)).offset(y: min(y, mid))
        default:
            EmptyView()
        }
    }

    @ViewBuilder private var knobView: some View {
        let size = knob
        switch theme.style {
        case .macintosh:
            Rectangle().fill(Color.white).overlay(Rectangle().strokeBorder(Color.black, lineWidth: 1))
                .frame(width: size.width, height: size.height)
        case .platinum:
            ZStack {
                Rectangle().fill(Palette.platinum)
                Bevel().padding(1)
                Rectangle().strokeBorder(Color.black, lineWidth: 1)
            }
            .frame(width: size.width, height: size.height)
        case .aqua:
            Gel(shape: Circle(), tint: .blue).frame(width: size.width, height: size.height)
                .shadow(color: .black.opacity(0.25), radius: 1, y: 1)
        case .leopard:
            Circle().fill(LinearGradient(colors: [Color.white, Color(hex: 0xDADADA)], startPoint: .top, endPoint: .bottom))
                .overlay(Circle().stroke(Color(hex: 0x8A8A8A), lineWidth: 1))
                .frame(width: size.width, height: size.height)
                .shadow(color: .black.opacity(0.15), radius: 1, y: 1)
        case .yosemite:
            Circle().fill(theme.dark ? Color(white: 0.8) : .white)
                .overlay(Circle().strokeBorder(Color.black.opacity(0.18), lineWidth: 0.5))
                .frame(width: size.width, height: size.height)
                .shadow(color: .black.opacity(0.25), radius: 1, y: 0.5)
        default:
            Circle().fill(Color.white).frame(width: size.width, height: size.height)
                .shadow(color: .black.opacity(0.3), radius: 1.5, y: 0.5)
        }
    }
}

// MARK: - Root

final class HeightBox: ObservableObject { @Published var natural: CGFloat = 0 }

/// Gives the panel its look: the theme for every control, the era's surface behind the content, and for the
/// eras before Dark Mode, light colours (and black and white for the first Mac).
struct ThemeRoot: ViewModifier {
    let theme: Theme
    func body(content: Content) -> some View {
        let styled = content
            .environment(\.theme, theme)
            .background(PanelBackdrop(theme: theme))
        if theme.style.forcesLight {
            styled.foregroundStyle(theme.ink, theme.secondaryInk)
                .environment(\.colorScheme, .light)
                .grayscale(theme.style == .macintosh ? 1 : 0)
        } else {
            styled
        }
    }
}

struct RootView: View {
    @ObservedObject var model: Model
    @StateObject private var box = HeightBox()
    @Environment(\.colorScheme) private var systemScheme

    private var theme: Theme {
        let style = model.settings.panelStyle.resolved
        return Theme(style: style, dark: !style.forcesLight && systemScheme == .dark)
    }

    private var page: some View {
        Group {
            switch model.page {
            case .main: MainPage(model: model)
            case .outputs: OutputsPage(model: model)
            case .apps: AppsPage(model: model)
            case .pro: ProPage(model: model)
            case .proDevice(let uid, let input): ProDevicePage(model: model, uid: uid, input: input)
            case .combine: CombinePage(model: model)
            case .output(let uid): OutputPage(model: model, uid: uid)
            case .input: InputPage(model: model)
            case .equalizer: EqualizerPage(model: model)
            case .spatial: SpatialPage(model: model)
            case .effects: SoundPage(model: model)
            case .headphones: HeadphonesPage(model: model)
            case .options: OptionsPage(model: model)
            case .advanced: AdvancedPage(model: model)
            case .updates: UpdatesPage(model: model)
            case .panelLook: PanelLookPage(model: model)
            case .barLook: BarLookPage(model: model)
            }
        }
        .padding(.vertical, 10)
        .frame(width: 320, alignment: .topLeading)
        .fixedSize(horizontal: false, vertical: true)
    }

    /// The panel's one height: the home page's, or the current page's until home has been measured.
    private var panelHeight: CGFloat? {
        let base = model.homeHeight > 0 ? model.homeHeight : box.natural
        guard base > 0 else { return nil }
        return min(max(base, 360), model.maxPanelHeight)
    }

    var body: some View {
        // Sizes come from onGeometryChange: with this toolchain onPreferenceChange only ever reports 0×0.
        Group {
            if model.staticLayout {
                page   // ImageRenderer (README art, snapshots) can't draw a ScrollView
            } else {
                // Always a scroll view, as tall as the home page (never taller than the screen): every page keeps
                // that size and scrolls.
                ScrollViewReader { proxy in
                    ScrollView(.vertical, showsIndicators: true) {
                        VStack(spacing: 0) {
                            Color.clear.frame(height: 0).id("top")
                            page.onGeometryChange(for: CGFloat.self) { $0.size.height } action: { h in
                                if abs(box.natural - h) > 0.5 { box.natural = h }
                                if model.page == .main, abs(model.homeHeight - h) > 0.5 { model.homeHeight = h }
                            }
                        }
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    .frame(width: 320, height: panelHeight)
                    .onChange(of: model.page) { proxy.scrollTo("top", anchor: .top) }
                }
            }
        }
        .modifier(ThemeRoot(theme: theme))
        .onGeometryChange(for: CGSize.self) { $0.size } action: { model.onSizeChange?($0) }
    }
}

// MARK: - Main page

struct MainPage: View {
    @ObservedObject var model: Model

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if model.showUpdateCard { UpdateCard(model: model) }
            OutputSection(model: model)
            if model.settings.showHeadphones, let h = model.headphones, h.hasNoiseControl || !model.outputIsHeadphones {
                PanelDivider().padding(.top, 4)
                HeadphonesSection(model: model, info: h)
            }
            if model.settings.showSoundControls {
                PanelDivider().padding(.top, 4)
                SoundSection(model: model)
            }
            if model.settings.showApps {
                PanelDivider().padding(.top, 4)
                AppsSection(model: model)
            }
            PanelDivider().padding(.top, 4)
            HeaderRow(title: "Output", subtitle: outputsSubtitle) { model.page = .outputs }
            OutputList(model: model)
            if model.settings.showMicrophone && !model.inputs.isEmpty {
                PanelDivider()
                InputSection(model: model)
            }
            PanelDivider()
            HoverRow(action: { model.page = .pro }) {
                HStack {
                    Text("Sound Pro").tfont(13)
                    Spacer()
                    Text("Formats, channels, combining").tfont(11).foregroundStyle(.secondary)
                }
            }
            HStack(spacing: 0) {
                HoverRow(action: { model.openSoundSettings() }) {
                    Text("Sound Settings…").tfont(13)
                }
                Button { model.page = .options } label: {
                    Image(systemName: "gearshape").tfont(13).foregroundStyle(.secondary)
                        .frame(width: 28, height: 28).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Timbre options")
                .accessibilityLabel("Timbre options")
                .padding(.trailing, 12)
            }
        }
    }
}

extension MainPage {
    /// Under "Output": what's automatic, or how to play to several.
    var outputsSubtitle: String? {
        if model.isGrouped { return "Playing to \(model.group.count) at once" }
        if model.priorities.outputs.automatic { return "Switches automatically" }
        return model.pickableOutputs.count > 1 ? "Tick several to play to all of them" : nil
    }
}

func percent(_ v: Double, _ settings: TimbreSettings) -> String? {
    settings.showPercentages ? "\(Int((v * 100).rounded()))%" : nil
}

struct OutputSection: View {
    @ObservedObject var model: Model

    var body: some View {
        let name = model.outputTitle
        VStack(alignment: .leading, spacing: 0) {
            HeaderRow(title: name, subtitle: subtitle, trailing: percent(model.muted ? 0 : model.volume, model.settings)) {
                if let o = model.output { model.page = .output(o.uid) }
            }
            PanelSlider(value: model.muted ? 0 : model.volume, onChange: { model.setVolume($0) },
                        leading: model.muted ? "speaker.slash.fill" : "speaker.fill", trailing: "speaker.wave.3.fill",
                        onLeadingTap: { model.setMuted(!model.muted) })
                .padding(.horizontal, 16).padding(.top, 4).padding(.bottom, model.isGrouped ? 4 : 8)
                .disabled(model.output == nil)
            if model.settings.showHeadphones, model.outputIsHeadphones, let h = model.headphones {
                Button { model.page = .headphones } label: { BatteryStrip(info: h) }
                    .buttonStyle(.plain)
                    .padding(.bottom, 6)
            }
            if model.isGrouped {
                ForEach(model.group, id: \.self) { uid in
                    if let d = model.device(uid) {
                        HStack(spacing: 8) {
                            Image(systemName: d.symbol).tfont(11).foregroundStyle(.secondary).frame(width: 16)
                            Text(d.name).tfont(11.5).lineLimit(1).frame(width: 92, alignment: .leading)
                            if model.isDemo || AudioSystem.hasVolume(d.id) {
                                PanelSlider(value: model.memberVolumes[uid] ?? model.volume, onChange: { model.setMemberVolume(uid, $0) },
                                            leading: "", trailing: "", compact: true)
                            } else {
                                Text("Fixed volume").tfont(11).foregroundStyle(.secondary)
                                Spacer()
                            }
                        }
                        .padding(.horizontal, 16).padding(.vertical, 2)
                    }
                }
                Color.clear.frame(height: 6)
            }
        }
    }


    private var subtitle: String? {
        var parts: [String] = []
        if let o = model.output, !model.hardwareVolume, !o.isMultiOutput { parts.append("Volume by Timbre") }
        let on = Plugin.allCases.filter { $0.isOn(model.sound) }
        if on.count == 1 { parts.append(on[0].name) } else if on.count > 1 { parts.append("\(on.count) sound effects on") }
        if case .failed = model.engineState, model.sound.isActive { parts = ["Sound effects paused"] }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

struct OutputList: View {
    @ObservedObject var model: Model

    var body: some View {
        let list = model.pickableOutputs
        BoundedList(rows: list.count, rowHeight: 36, maxHeight: 290, scrolls: !model.staticLayout) {
            ForEach(list) { d in
                let inGroup = model.isGrouped && model.group.contains(d.uid)
                let current = model.output?.uid == d.uid || inGroup
                DeviceRow(device: d, active: current, subtitle: subtitle(d), showIcon: model.settings.showDeviceIcons,
                          tick: list.count > 1 ? (on: current, action: { model.toggleInGroup(d) }) : nil) {
                    model.choose(d)
                }
            }
        }
    }

    private func subtitle(_ d: AudioDevice) -> String? {
        if let h = model.headphones, Headphones.address(fromAudioUID: d.uid) == h.address {
            let levels = [h.batteryLeft, h.batteryRight].compactMap { $0 }
            if let low = levels.min() { return "\(low)%" }
            if let s = h.batterySingle { return "\(s)%" }
        }
        return nil
    }
}

struct InputSection: View {
    @ObservedObject var model: Model

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HeaderRow(title: model.input?.name ?? "No Microphone", subtitle: model.micsMuted ? "Microphone · all muted" : "Microphone",
                      trailing: percent(model.inputMuted ? 0 : model.inputVolume, model.settings)) { model.page = .input }
            if model.micsMuted {
                HoverRow(action: { model.setMicsMuted(false) }) {
                    HStack(spacing: 8) {
                        Image(systemName: "mic.slash.fill").foregroundStyle(.red)
                        Text("No app can hear you").tfont(12.5)
                        Spacer()
                        Text("Unmute").tfont(12, .semibold)
                    }
                }
            }
            if model.inputHasVolume {
                PanelSlider(value: model.inputMuted ? 0 : model.inputVolume, onChange: { model.setInputVolume($0) },
                            leading: model.inputMuted ? "mic.slash.fill" : "mic.fill", trailing: "mic.fill",
                            onLeadingTap: { model.setInputMuted(!model.inputMuted) })
                    .padding(.horizontal, 16).padding(.top, 4).padding(.bottom, 4)
            }
            if model.inputs.count > 1 {
                ForEach(model.inputs) { d in
                    CheckRow(title: d.name, checked: model.input?.uid == d.uid) { model.chooseInput(d) }
                }
            }
            CallQualityNote(model: model)
        }
    }
}

/// Bluetooth headphones drop to call quality while their own mic is in use. Says so, and offers a better mic.
struct CallQualityNote: View {
    @ObservedObject var model: Model

    var body: some View {
        if let i = model.input, let o = model.output, i.isBluetooth, let a = i.bluetoothAddress,
           (o.bluetoothAddress == a || model.group.contains { model.device($0)?.bluetoothAddress == a }),
           let better = model.inputs.first(where: { !$0.isBluetooth && $0.kind == .builtInMic }) ?? model.inputs.first(where: { !$0.isBluetooth }) {
            VStack(alignment: .leading, spacing: 6) {
                Text("While an app uses \(i.name)'s mic, their sound drops to call quality.")
                    .tfont(11).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Button("Use \(better.name)") { model.chooseInput(better) }.buttonStyle(PillButtonStyle())
            }
            .padding(.horizontal, 16).padding(.top, 6).padding(.bottom, 2)
        }
    }
}

struct HeadphonesSection: View {
    @ObservedObject var model: Model
    let info: HeadphoneInfo

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if model.outputIsHeadphones {
                HeaderRow(title: "Noise Control", subtitle: info.listeningMode?.label) { model.page = .headphones }
            } else {
                HeaderRow(title: info.name, subtitle: info.model?.name) { model.page = .headphones }
                BatteryStrip(info: info).padding(.bottom, info.hasNoiseControl ? 6 : 2)
            }
            if info.hasNoiseControl {
                HStack(alignment: .top, spacing: 0) {
                    ForEach(info.modes, id: \.self) { m in
                        RoundToggle(title: m.label, symbol: m.symbol, isOn: info.listeningMode == m,
                                    status: "", busy: model.headphoneBusy == m) {
                            model.setListeningMode(m)
                        }
                    }
                }
                .padding(.horizontal, 6).padding(.top, 2)
            }
            if let msg = model.headphoneMessage { Note(msg, color: .red) }
        }
    }
}

struct SoundSection: View {
    @ObservedObject var model: Model

    var body: some View {
        let s = model.sound
        VStack(alignment: .leading, spacing: 0) {
            HeaderRow(title: "Sound", subtitle: summary) { model.page = .effects }
            HStack(spacing: 0) {
                RoundToggle(title: "Equalizer", symbol: "slider.vertical.3", isOn: s.eqOn,
                            status: s.eqOn ? (EQ.preset(matching: s.eqGains)?.name ?? "Custom") : "Off") {
                    model.updateSound { $0.eqOn.toggle() }
                }
                SpatialPod(model: model)
                BoostButton(model: model)
            }
            .padding(.horizontal, 10).padding(.top, 2)
            if case .failed(let why) = model.engineState, model.sound.isActive {
                EngineProblem(model: model, why: why)
            }
        }
    }

    private var summary: String? {
        let on = Plugin.allCases.filter { $0.isOn(model.sound) }
        if on.isEmpty { return "Equalizer, Spatial Audio and effects" }
        return on.map(\.name).joined(separator: ", ")
    }
}

/// Shown when the engine couldn't start: usually the audio-capture permission.
struct EngineProblem: View {
    @ObservedObject var model: Model
    let why: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(why).tfont(11).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                Button("Try Again") { model.retryEngine() }.buttonStyle(PillButtonStyle())
                Button("Privacy Settings…") {
                    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AudioCapture") {
                        NSWorkspace.shared.open(url)
                    }
                }
                .buttonStyle(PillButtonStyle())
            }
        }
        .padding(.horizontal, 16).padding(.top, 8)
    }
}

// MARK: - Detail pages

struct OutputPage: View {
    @ObservedObject var model: Model
    let uid: String

    var body: some View {
        let d = model.device(uid) ?? model.output
        VStack(alignment: .leading, spacing: 0) {
            DetailHeader(title: model.isGrouped && d?.isMultiOutput == true ? "Several Outputs" : (d?.name ?? "Output")) { model.page = .main }
            if let d {
                HStack(spacing: 12) {
                    DeviceIcon(symbol: d.symbol, active: true, size: 44)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(d.isMultiOutput ? "Playing to \(model.group.count) outputs" : d.name).tfont(13, .semibold)
                        Text(details(d)).tfont(11).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 16).padding(.vertical, 6)
                if !model.hardwareVolume && !d.isMultiOutput {
                    Note("This output has no volume control of its own, so macOS can't change its volume. Timbre sets it instead, and the volume keys work for it while Timbre is open.")
                }
                if d.isMultiOutput {
                    Note("Every output plays the same sound, kept in time with the first. Bluetooth outputs can lag a little behind wired ones.")
                }
                PanelDivider()
                SectionTitle(text: "Sample Rate")
                if model.sampleRates.count > 1 {
                    let rates = model.sampleRates.filter { $0 >= 44_100 }.suffix(4)
                    ChoiceChips(options: rates.map { ($0, Self.kHz($0)) }, selected: model.sampleRate) { model.setSampleRate($0) }
                } else {
                    Note(Self.kHz(model.sampleRate))
                }
                VStack(alignment: .leading, spacing: 3) {
                    if let bits = model.bitDepth { infoRow("Bit depth", "\(bits)-bit") }
                    if let ms = model.deviceLatency { infoRow("Output latency", String(format: "%.1f ms", ms)) }
                    if let added = model.engineLatency { infoRow("Added by Timbre", String(format: "%.1f ms", added)) }
                }
                .padding(.horizontal, 16).padding(.vertical, 4)
                if let h = model.headphones, Headphones.address(fromAudioUID: d.uid) == h.address {
                    PanelDivider()
                    HeaderRow(title: h.model?.kind == .beats ? "Beats Settings" : "AirPods Settings",
                              subtitle: h.hasNoiseControl ? "Battery and noise control" : "Battery") { model.page = .headphones }
                }
                if model.output?.uid != d.uid && !d.isMultiOutput {
                    PanelDivider()
                    HoverRow(action: { model.choose(d) }) { Text("Play Sound Here").tfont(13) }
                }
            }
        }
        .onAppear { model.refresh() }
    }

    static func kHz(_ r: Double) -> String {
        r <= 0 ? "—" : (r.truncatingRemainder(dividingBy: 1000) == 0 ? String(format: "%.0f kHz", r / 1000) : String(format: "%.1f kHz", r / 1000))
    }

    private func details(_ d: AudioDevice) -> String {
        if d.isMultiOutput { return model.group.compactMap { model.device($0)?.name }.joined(separator: ", ") }
        var parts = [d.transportLabel]
        if d.outputChannels > 2 { parts.append("\(d.outputChannels) channels") }
        return parts.joined(separator: " · ")
    }

    private func infoRow(_ k: String, _ v: String) -> some View {
        HStack {
            Text(k).tfont(12)
            Spacer()
            Text(v).tfont(12, mono: true).foregroundStyle(.secondary)
        }
    }
}

struct InputPage: View {
    @ObservedObject var model: Model

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            DetailHeader(title: "Microphone") { model.page = .main }
            if model.inputHasVolume {
                SectionTitle(text: "Input Volume")
                PanelSlider(value: model.inputMuted ? 0 : model.inputVolume, onChange: { model.setInputVolume($0) },
                            leading: model.inputMuted ? "mic.slash.fill" : "mic.fill", trailing: "mic.fill",
                            onLeadingTap: { model.setInputMuted(!model.inputMuted) })
                    .padding(.horizontal, 16).padding(.vertical, 6)
                PanelDivider()
            }
            SectionTitle(text: "Input")
            ForEach(model.inputs) { d in
                DeviceRow(device: d, active: model.input?.uid == d.uid, subtitle: d.transportLabel,
                          showIcon: model.settings.showDeviceIcons) { model.chooseInput(d) }
            }
            CallQualityNote(model: model)
            PanelDivider().padding(.top, 4)
            SettingSwitch(title: "Mute every microphone",
                          subtitle: model.unmutableMics.isEmpty ? (model.settings.micShortcut == .off ? "No app can hear you until you unmute. Set a shortcut in Advanced Settings."
                                                                                                     : "Or press \(model.settings.micShortcut.label) in any app")
                                                                : "Can't mute \(model.unmutableMics.joined(separator: ", ")): it has no mute or volume",
                          isOn: model.micsMuted) { model.setMicsMuted($0) }
            PanelDivider().padding(.top, 4)
            SectionTitle(text: "Priority")
            PriorityEditor(model: model, input: true)
            PanelDivider().padding(.top, 6)
            Note("Timbre never listens to your microphone. It only changes which one apps use, and its volume.")
                .padding(.top, 4)
        }
    }
}

struct EqualizerPage: View {
    @ObservedObject var model: Model

    var body: some View {
        let s = model.sound
        VStack(alignment: .leading, spacing: 0) {
            DetailHeader(title: "Equalizer") { model.page = .effects }
            SettingSwitch(title: "Equalizer", subtitle: EQ.preset(matching: s.eqGains)?.name ?? "Custom",
                          isOn: s.eqOn) { v in model.updateSound { $0.eqOn = v } }
            EQCurve(sections: EQ.sections(s.eqGains, rate: 48_000), on: s.eqOn)
                .frame(height: 64)
                .padding(.horizontal, 16).padding(.vertical, 6)
            HStack(spacing: 2) {
                ForEach(EQ.frequencies.indices, id: \.self) { i in
                    BandSlider(gain: s.eqGains[i], label: EQ.labels[i]) { model.setEQGain(i, $0) }
                }
            }
            .frame(height: 150)
            .frame(maxWidth: .infinity)
            .opacity(s.eqOn ? 1 : 0.55)
            .padding(.vertical, 4)
            Note("Drag a band to change it. Double-click a band to set it back to 0.")
            PanelDivider()
            SectionTitle(text: "Presets")
            let columns = [GridItem(.flexible(), spacing: 5), GridItem(.flexible(), spacing: 5), GridItem(.flexible(), spacing: 5)]
            LazyVGrid(columns: columns, spacing: 5) {
                ForEach(EQ.presets) { p in
                    ChipButton(title: p.name, on: s.eqOn && EQ.preset(matching: s.eqGains)?.id == p.id) { model.choosePreset(p) }
                }
            }
            .padding(.horizontal, 16).padding(.vertical, 4)
        }
    }
}

struct SpatialPage: View {
    @ObservedObject var model: Model

    var body: some View {
        let s = model.sound
        let headphones = model.output?.isHeadphones == true || model.headphones != nil
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                DetailHeader(title: "Spatial Audio") { model.page = .effects }
                BetaTag().padding(.trailing, 16)
            }
            CheckRow(title: "Off", subtitle: "Stereo, as it was mixed", checked: s.spatial == .off) { model.setSpatial(.off) }
            CheckRow(title: "Fixed", subtitle: "Sound comes from speakers in front of you, not from inside your head",
                     checked: s.spatial == .fixed) { model.setSpatial(.fixed) }
            CheckRow(title: "Head Tracked",
                     subtitle: model.headTrackingAvailable ? "The speakers stay put when you turn your head"
                        : "Needs AirPods or Beats that track your head",
                     checked: s.spatial == .headTracked) { model.setSpatial(.headTracked) }
                .opacity(model.headTrackingAvailable || s.spatial == .headTracked ? 1 : 0.45)
                .disabled(!model.headTrackingAvailable && s.spatial != .headTracked)
            PanelDivider()
            SectionTitle(text: "Room")
            ChoiceChips(options: SpatialRoom.allCases.map { ($0, $0.label) }, selected: s.room) { v in model.updateSound { $0.room = v } }
            Note(roomText(s.room))
            PanelDivider()
            Note(renderText(headphones: headphones))
            if model.headphones != nil {
                Note("If Spatialize Stereo is on in Control Center's sound menu, turn it off so the two don't stack.")
            }
            if model.spatialPersonalized && s.spatial != .off {
                Note("Using your Personalized Spatial Audio profile.")
            }
            if case .failed(let why) = model.engineState, s.spatial != .off { EngineProblem(model: model, why: why) }
        }
    }

    private func roomText(_ r: SpatialRoom) -> String {
        switch r {
        case .none: return "No room: the speakers alone, like a treated studio."
        case .small: return "A small, quiet room. Subtle."
        case .medium: return "A living room. The most natural for films and TV."
        case .large: return "A concert hall, for live recordings and orchestral music."
        }
    }

    private func renderText(headphones: Bool) -> String {
        guard let o = model.output else { return "" }
        if headphones {
            return "Rendered by Apple's own spatial audio engine (the one behind spatial audio on AirPods), for any headphones. Beta: tell us how it sounds."
        }
        if o.kind == .builtInSpeakers {
            return "On your Mac's speakers, Apple's spatial engine widens the sound beyond the edges of the Mac. Beta."
        }
        return "On external speakers the sound stays as it is; the room still applies. Spatial Audio is made for headphones and Mac speakers."
    }
}

struct BetaTag: View {
    @Environment(\.theme) private var theme
    var body: some View {
        Text("BETA").tfont(9, .bold).tracking(theme.isClassic ? 0 : 0.6)
            .padding(.horizontal, 6).padding(.vertical, 2)
            .foregroundStyle(theme.isClassic ? theme.ink : theme.accent)
            .background {
                if theme.isClassic { Rectangle().strokeBorder(theme.ink, lineWidth: 1) }
                else { Capsule().fill(theme.accent.opacity(0.16)) }
            }
    }
}

/// Timbre's sound effects: everything that changes the sound, in one place.
struct SoundPage: View {
    @ObservedObject var model: Model

    var body: some View {
        let s = model.sound
        VStack(alignment: .leading, spacing: 0) {
            DetailHeader(title: "Sound") { model.page = .main }
            HeaderRow(title: "Equalizer", subtitle: s.eqOn ? (EQ.preset(matching: s.eqGains)?.name ?? "Custom") : "Off") { model.page = .equalizer }
            HeaderRow(title: "Spatial Audio", subtitle: s.spatial == .off ? "Off" : "\(s.spatial.label) · \(s.room.label)") { model.page = .spatial }
            PanelDivider()
            SectionTitle(text: "Effects")
            ValueSlider(title: "Bass Boost", value: s.bassBoost, range: 0...12,
                        text: s.bassBoost < 0.05 ? "Off" : String(format: "+%.1f dB", s.bassBoost)) { v in
                model.updateSound { $0.bassBoost = (v * 2).rounded() / 2 }
            }
            ValueSlider(title: "Volume Boost", value: s.volumeBoost, range: 0...12,
                        text: s.volumeBoost < 0.05 ? "Off" : String(format: "+%.1f dB", s.volumeBoost)) { v in
                model.updateSound { $0.volumeBoost = (v * 2).rounded() / 2 }
            }
            ValueSlider(title: "Balance", value: s.balance, range: -1...1, text: balanceText(s.balance), tint: .clear) { v in
                model.updateSound { $0.balance = abs(v) < 0.04 ? 0 : (v * 50).rounded() / 50 }
            }
            effect(.clarity, isOn: s.clarity) { v in model.updateSound { $0.clarity = v } }
            effect(.nightMode, isOn: s.nightMode) { v in model.updateSound { $0.nightMode = v } }
            effect(.crossfeed, isOn: s.crossfeed) { v in model.updateSound { $0.crossfeed = v } }
            effect(.mono, isOn: s.mono) { v in model.updateSound { $0.mono = v } }
            if case .failed(let why) = model.engineState, s.isActive { EngineProblem(model: model, why: why) }
            PanelDivider()
            SettingSwitch(title: "Remember for each output",
                          subtitle: model.settings.soundPerOutput ? "This sound belongs to \(model.output?.name ?? "this output"). Others keep their own."
                                                                  : "Headphones and speakers each keep their own equalizer and effects",
                          isOn: model.settings.soundPerOutput) { v in model.updateSettings { $0.soundPerOutput = v } }
            PanelDivider()
            Note(s.isActive ? statusText : "With everything off, Timbre doesn't touch your sound at all.")
            if s.isActive {
                HoverRow(action: { model.updateSound { $0 = SoundSettings() } }) {
                    Text("Turn Everything Off").tfont(13)
                }
            }
        }
    }

    private var statusText: String {
        var t = "Timbre processes the sound on your Mac, as it plays. Nothing is recorded or sent anywhere."
        if let ms = model.engineLatency { t += String(format: " Adds %.0f ms.", ms) }
        if s_crossfeedHidden { t += " Crossfeed rests while Spatial Audio is on." }
        return t
    }

    private var s_crossfeedHidden: Bool { model.sound.crossfeed && model.sound.spatial != .off }

    private func balanceText(_ b: Double) -> String {
        if abs(b) < 0.005 { return "Centre" }
        return b < 0 ? "Left \(Int((-b * 100).rounded()))%" : "Right \(Int((b * 100).rounded()))%"
    }

    private func effect(_ p: Plugin, isOn: Bool, _ set: @escaping (Bool) -> Void) -> some View {
        SettingSwitch(title: p.name, subtitle: p.summary, isOn: isOn, onChange: set)
    }
}

struct HeadphonesPage: View {
    @ObservedObject var model: Model

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            DetailHeader(title: model.headphones?.name ?? "Headphones") { model.page = .main }
            if let h = model.headphones {
                if let m = h.model { Note(m.name) }
                BatteryStrip(info: h).padding(.vertical, 4)
                PanelDivider()
                SectionTitle(text: "Noise Control")
                if h.hasNoiseControl {
                    ForEach(h.modes, id: \.self) { m in
                        CheckRow(title: m.label, subtitle: description(m), checked: h.listeningMode == m,
                                 busy: model.headphoneBusy == m) { model.setListeningMode(m) }
                    }
                    if let msg = model.headphoneMessage { Note(msg, color: .red) }
                } else {
                    Note("\(h.name) doesn't have noise control.")
                }
                PanelDivider()
                HeaderRow(title: "Spatial Audio", subtitle: model.sound.spatial == .off ? "Off" : "\(model.sound.spatial.label) · \(model.sound.room.label)") { model.page = .spatial }
                PanelDivider()
                HoverRow(action: { model.openBluetoothSettings() }) {
                    Text("More Settings in Bluetooth…").tfont(13)
                }
                Note("Press-and-hold actions, Conversation Awareness and ear-tip fit live in Bluetooth settings, next to your \(h.model?.kind == .beats ? "Beats" : "AirPods").")
            } else {
                Note("Connect AirPods or Beats to see their battery and noise control here.")
            }
        }
    }

    private func description(_ m: ListeningMode) -> String {
        switch m {
        case .off: return "Nothing added or taken away"
        case .noiseCancellation: return "Blocks out the world around you"
        case .transparency: return "Lets the world around you in"
        case .adaptive: return "Changes with the noise around you"
        }
    }
}

struct OptionsPage: View {
    @ObservedObject var model: Model

    private var updatesSubtitle: String {
        let v = "Version \(model.currentVersion.description)"
        if !model.settings.checkForUpdates { return v + " · checks off" }
        if let u = model.availableUpdate { return v + " · \(u.version.description) available" }
        return model.lastUpdateCheck == nil ? v : v + " · up to date"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            DetailHeader(title: "Timbre") { model.page = .main }
            HStack {
                Text("Open at Login").tfont(13)
                Spacer()
                PanelSwitch(isOn: model.launchAtLogin) { model.setLaunchAtLogin($0) }
            }
            .padding(.horizontal, 16).padding(.vertical, 6)
            HeaderRow(title: "Advanced Settings", subtitle: "Volume keys, volume bar, menu bar, shortcut and more") {
                model.page = .advanced
            }
            HeaderRow(title: "Updates", subtitle: updatesSubtitle) { model.page = .updates }
            PanelDivider()
            SectionTitle(text: "Permissions")
            CheckRow(title: "Audio Capture", subtitle: "Asked for the first time you turn on a sound effect. Lets Timbre process what's playing, on your Mac only.",
                     checked: model.engineState == .running) {
                if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AudioCapture") { NSWorkspace.shared.open(url) }
            }
            CheckRow(title: "Accessibility", subtitle: model.accessibilityTrusted
                     ? "Allowed: used only for the volume keys on outputs macOS can't set"
                     : "Not allowed: needed only for the volume keys on HDMI and DisplayPort speakers", checked: model.accessibilityTrusted) {
                Accessibility.openSettings()
            }
            PanelDivider()
            HoverRow(action: { NSApp.terminate(nil) }) {
                HStack {
                    Text("Quit Timbre").tfont(13)
                    Spacer()
                    Text("Version \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev")")
                        .tfont(11).foregroundStyle(.secondary)
                }
            }
        }
    }
}
