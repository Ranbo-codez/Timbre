import AppKit
import SwiftUI

// Looks (Options › Advanced › Look): the panel and the volume bar can each be drawn the way a past
// version of the Mac drew its menus and its volume bar. Everything here is drawn in code from measurements
// of screenshots; no Apple artwork or fonts are copied. Silom and Krungthep are fonts that come with macOS.

enum OSRelease {
    static let version = ProcessInfo.processInfo.operatingSystemVersion
    static var major: Int { version.majorVersion }
    static var minor: Int { version.minorVersion }
}

// MARK: - Panel styles

enum PanelStyle: String, Codable, CaseIterable, Identifiable {
    case automatic, macintosh, platinum, aqua, leopard, yosemite, bigSur, glass
    var id: String { rawValue }

    var name: String {
        switch self {
        case .automatic: return "Automatic"
        case .macintosh: return "Macintosh"
        case .platinum: return "Platinum"
        case .aqua: return "Aqua"
        case .leopard: return "Leopard"
        case .yosemite: return "Yosemite"
        case .bigSur: return "Big Sur"
        case .glass: return "Liquid Glass"
        }
    }

    var era: String {
        switch self {
        case .automatic: return "Matches your macOS (\(Self.forRunningSystem.name))"
        case .macintosh: return "System 1, 1984"
        case .platinum: return "Mac OS 8 and 9"
        case .aqua: return "Mac OS X 10.0 to 10.4"
        case .leopard: return "Mac OS X 10.5 to 10.9"
        case .yosemite: return "OS X 10.10 to macOS 10.15"
        case .bigSur: return "macOS 11 to 15"
        case .glass: return "macOS 26 and later"
        }
    }

    /// One line for the Look section.
    var summary: String { self == .automatic ? "Automatic (matches your macOS: \(resolved.name))" : "\(name) (\(era))" }

    static var forRunningSystem: PanelStyle { OSRelease.major >= 26 ? .glass : .bigSur }
    var resolved: PanelStyle { self == .automatic ? Self.forRunningSystem : self }

    /// The volume bar from the same years.
    var matchingBar: BarStyle {
        switch self {
        case .automatic: return .automatic
        case .macintosh: return .macintosh
        case .platinum: return .platinum
        case .aqua, .leopard: return .aqua
        case .yosemite, .bigSur: return .yosemite
        case .glass:
            let own = BarStyle.forRunningSystem
            return own == .tahoe || own == .segmented ? own : .segmented
        }
    }

    /// Eras before Dark Mode existed are always drawn light.
    var forcesLight: Bool { [.macintosh, .platinum, .aqua, .leopard].contains(self) }

    init(from decoder: Decoder) throws {
        self = PanelStyle(rawValue: (try? decoder.singleValueContainer().decode(String.self)) ?? "") ?? .automatic
    }
}

// MARK: - Volume bar styles

enum BarStyle: String, Codable, CaseIterable, Identifiable {
    case automatic, macintosh, platinum, aqua, yosemite, tahoe, segmented
    var id: String { rawValue }

    var name: String {
        switch self {
        case .automatic: return "Automatic"
        case .macintosh: return "Macintosh"
        case .platinum: return "Platinum"
        case .aqua: return "Aqua"
        case .yosemite: return "Yosemite"
        case .tahoe: return "Tahoe"
        case .segmented: return "macOS 27"
        }
    }

    var era: String {
        switch self {
        case .automatic: return "Matches your macOS (\(Self.forRunningSystem.name))"
        case .macintosh: return "Inspired by System 1, 1984, which had no bar on screen"
        case .platinum: return "Inspired by Mac OS 8 and 9, which had no bar on screen"
        case .aqua: return "Mac OS X, up to 10.9"
        case .yosemite: return "OS X 10.10 to macOS 15"
        case .tahoe: return "macOS 26 to 27.1"
        case .segmented: return "macOS 27.2 and later"
        }
    }

    /// One line for the Look section.
    var summary: String {
        switch self {
        case .automatic: return "Automatic (matches your macOS: \(resolved.name))"
        case .macintosh: return "Macintosh (inspired by System 1)"
        case .platinum: return "Platinum (inspired by Mac OS 8 and 9)"
        case .segmented: return "macOS 27 (27.2 and later)"
        default: return "\(name) (\(era))"
        }
    }

    static var forRunningSystem: BarStyle {
        if OSRelease.major < 26 { return .yosemite }
        if OSRelease.major == 26 || (OSRelease.major == 27 && OSRelease.minor < 2) { return .tahoe }
        return .segmented
    }
    var resolved: BarStyle { self == .automatic ? Self.forRunningSystem : self }

    /// Panels from the same years; the first is used when the bar is chosen and the panel has to follow.
    var matchingPanels: [PanelStyle] {
        switch self {
        case .automatic: return [.automatic]
        case .macintosh: return [.macintosh]
        case .platinum: return [.platinum]
        case .aqua: return [.leopard, .aqua]
        case .yosemite: return [.yosemite, .bigSur]
        case .tahoe, .segmented: return [.glass]
        }
    }

    init(from decoder: Decoder) throws {
        self = BarStyle(rawValue: (try? decoder.singleValueContainer().decode(String.self)) ?? "") ?? .automatic
    }
}

// MARK: - Theme

/// The resolved look the panel's views draw with, passed down the SwiftUI environment.
struct Theme {
    var style: PanelStyle = .glass
    var dark = false

    var isClassic: Bool { style == .macintosh || style == .platinum }
    /// Menus of the time: a full-width selection colour with white text.
    var menuSelection: Bool { [.macintosh, .platinum, .aqua, .leopard, .yosemite].contains(style) }
    /// Check boxes rather than switches (switches came to the Mac with macOS 10.15 and Big Sur).
    var usesCheckboxes: Bool { [.macintosh, .platinum, .aqua, .leopard, .yosemite].contains(style) }

    /// The era's typeface at roughly the size the panel asks for.
    func font(_ size: CGFloat, _ weight: Font.Weight = .regular, mono: Bool = false) -> Font {
        let strong = [Font.Weight.semibold, .bold, .heavy, .black].contains(weight)
        var f: Font
        switch style {
        case .macintosh, .platinum:
            if size > 14 { f = .system(size: size, weight: weight) }              // symbols
            else if size >= 12.5 || strong { f = .custom(style == .macintosh ? "Silom" : "Krungthep", size: 12) }
            else if size < 10.5 { f = .custom("Geneva", size: 9) }
            else { f = .custom("Geneva", size: 10) }
        case .aqua, .leopard:
            if size > 14 { f = .system(size: size, weight: weight) }
            else { f = .custom("Lucida Grande", size: size); if strong { f = f.bold() } }
        default:
            f = .system(size: size, weight: weight)
        }
        return mono ? f.monospacedDigit() : f
    }

    var ink: Color {
        switch style {
        case .macintosh, .platinum, .aqua, .leopard: return .black
        default: return .primary
        }
    }
    var secondaryInk: Color {
        switch style {
        case .macintosh: return .black
        case .platinum: return Color(white: 0.27)
        case .aqua, .leopard: return Color(white: 0.38)
        default: return .secondary
        }
    }
    /// On-states: switches, chosen chips, slider fills.
    var accent: Color {
        switch style {
        case .macintosh: return .black
        case .platinum: return Palette.platinumHighlight
        case .aqua: return Palette.aquaBlue
        case .leopard: return Palette.leopardBlue
        default: return .accentColor
        }
    }
    /// A light hairline between groups.
    var faint: Color { style.forcesLight ? Color.black.opacity(0.12) : Color.primary.opacity(0.12) }
}

private struct ThemeKey: EnvironmentKey { static let defaultValue = Theme() }
extension EnvironmentValues {
    var theme: Theme {
        get { self[ThemeKey.self] }
        set { self[ThemeKey.self] = newValue }
    }
}

private struct ThemedFont: ViewModifier {
    @Environment(\.theme) private var theme
    let size: CGFloat
    let weight: Font.Weight
    let mono: Bool
    func body(content: Content) -> some View { content.font(theme.font(size, weight, mono: mono)) }
}

extension View {
    /// The panel's font at this size and weight, in the chosen era's typeface.
    func tfont(_ size: CGFloat, _ weight: Font.Weight = .regular, mono: Bool = false) -> some View {
        modifier(ThemedFont(size: size, weight: weight, mono: mono))
    }
}

// MARK: - Palette (measured)

enum Palette {
    // Mac OS 8–9, measured from a lossless Mac OS 9 screenshot.
    static let platinum = Color(hex: 0xDDDDDD)
    static let platinumBevelDark = Color(hex: 0x999999)
    static let platinumEngrave = Color(hex: 0x888888)
    static let platinumHighlight = Color(hex: 0x333399)
    static let platinumShadow = Color(hex: 0x222222)
    static let platinumProgress = Color(hex: 0x6363CE)

    // Mac OS X Aqua and Leopard blues.
    static let aquaBlue = Color(hex: 0x3A7BEA)
    static let leopardBlue = Color(hex: 0x3875D7)
    static let aquaSelection = LinearGradient(stops: [
        .init(color: Color(hex: 0x6FA2F6), location: 0), .init(color: Color(hex: 0x4A85EE), location: 0.5),
        .init(color: Color(hex: 0x3A76EA), location: 0.5), .init(color: Color(hex: 0x2E6CE6), location: 1),
    ], startPoint: .top, endPoint: .bottom)
    static let leopardSelection = LinearGradient(colors: [Color(hex: 0x6B9AF4), Color(hex: 0x2F63E2)],
                                                 startPoint: .top, endPoint: .bottom)
    static let yosemiteBlue = LinearGradient(colors: [Color(hex: 0x6CB3FA), Color(hex: 0x0D81FF)],
                                             startPoint: .top, endPoint: .bottom)
}

extension Color {
    init(hex: UInt32, alpha: Double = 1) {
        self.init(.sRGB, red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255, opacity: alpha)
    }
}

// MARK: - Drawing pieces

/// Mac OS 8–9 bevel: a light edge on the top and left and a dark one on the bottom and right (or the
/// reverse, pressed in). Drawn inside the frame, one point wide.
struct Bevel: View {
    var raised = true
    var light = Color.white
    var dark = Palette.platinumBevelDark
    var body: some View {
        GeometryReader { g in
            let w = g.size.width, h = g.size.height
            Path { p in p.move(to: .init(x: 0.5, y: h - 1)); p.addLine(to: .init(x: 0.5, y: 0.5)); p.addLine(to: .init(x: w - 1, y: 0.5)) }
                .stroke(raised ? light : dark, lineWidth: 1)
            Path { p in p.move(to: .init(x: 1, y: h - 0.5)); p.addLine(to: .init(x: w - 0.5, y: h - 0.5)); p.addLine(to: .init(x: w - 0.5, y: 1)) }
                .stroke(raised ? dark : light, lineWidth: 1)
        }
    }
}

/// A 50% grey made of alternating black and white points, as a black-and-white Mac drew grey.
struct Dither: View {
    var color = Color.black
    var body: some View {
        Canvas { ctx, size in
            var p = Path()
            for y in 0..<Int(size.height.rounded(.up)) {
                for x in stride(from: y % 2, to: Int(size.width.rounded(.up)), by: 2) { p.addRect(CGRect(x: x, y: y, width: 1, height: 1)) }
            }
            ctx.fill(p, with: .color(color))
        }
    }
}

/// Early Aqua's pinstripes: one-point lines of white and very light grey.
struct Pinstripes: View {
    var body: some View {
        Canvas { ctx, size in
            ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(.white))
            var p = Path()
            for y in stride(from: 1, to: Int(size.height.rounded(.up)), by: 2) { p.addRect(CGRect(x: 0, y: CGFloat(y), width: size.width, height: 1)) }
            ctx.fill(p, with: .color(Color(hex: 0xF2F2F2)))
        }
    }
}

enum GelTint { case blue, pearl, graphite }

/// Aqua's "lickable" gel: a glossy top half, a split, and a glow at the bottom.
struct Gel<S: Shape>: View {
    let shape: S
    var tint: GelTint = .blue
    var pressed = false

    var body: some View {
        let stops: [Gradient.Stop]
        let edge: Color
        switch tint {
        case .blue:
            let d = pressed ? 0.82 : 1
            stops = [.init(color: Color(hex: 0xCFE3FB).dim(d), location: 0), .init(color: Color(hex: 0x7DB1F3).dim(d), location: 0.49),
                     .init(color: Color(hex: 0x4A8CEC).dim(d), location: 0.5), .init(color: Color(hex: 0x9CCBFA).dim(d), location: 1)]
            edge = Color(hex: 0x2457B3)
        case .pearl:
            let d = pressed ? 0.85 : 1
            stops = [.init(color: Color(hex: 0xFFFFFF).dim(d), location: 0), .init(color: Color(hex: 0xF3F3F3).dim(d), location: 0.49),
                     .init(color: Color(hex: 0xDCDCDC).dim(d), location: 0.5), .init(color: Color(hex: 0xF5F5F5).dim(d), location: 1)]
            edge = Color(hex: 0x8C8C8C)
        case .graphite:
            stops = [.init(color: Color(hex: 0xE4E8EC), location: 0), .init(color: Color(hex: 0xB4BCC5), location: 0.49),
                     .init(color: Color(hex: 0x8E99A5), location: 0.5), .init(color: Color(hex: 0xC2CAD2), location: 1)]
            edge = Color(hex: 0x5C6670)
        }
        return shape.fill(LinearGradient(stops: stops, startPoint: .top, endPoint: .bottom))
            .overlay(shape.stroke(edge, lineWidth: 1))
    }
}

extension Color {
    /// Darker by a factor (1 = unchanged), for pressed states.
    func dim(_ f: Double) -> Color {
        guard f < 1, let c = NSColor(self).usingColorSpace(.sRGB) else { return self }
        return Color(.sRGB, red: c.redComponent * f, green: c.greenComponent * f, blue: c.blueComponent * f, opacity: c.alphaComponent)
    }
}

// MARK: - Panel surfaces

/// What sits behind the panel's content. Glass and translucent styles get their material from the window;
/// the older styles are drawn here, edges and shadows included.
struct PanelBackdrop: View {
    let theme: Theme
    var body: some View {
        switch theme.style {
        case .macintosh:
            // White, a one-point black frame and a one-point shadow on the right and bottom.
            ZStack(alignment: .topLeading) {
                Rectangle().fill(Color.black).padding(.leading, 1).padding(.top, 1)
                Rectangle().fill(Color.white).overlay(Rectangle().strokeBorder(Color.black, lineWidth: 1))
                    .padding(.trailing, 1).padding(.bottom, 1)
            }
        case .platinum:
            ZStack(alignment: .topLeading) {
                Rectangle().fill(Palette.platinumShadow).padding(.leading, 1).padding(.top, 1)
                ZStack {
                    Rectangle().fill(Palette.platinum)
                    Bevel().padding(1)
                    Rectangle().strokeBorder(Color.black, lineWidth: 1)
                }
                .padding(.trailing, 1).padding(.bottom, 1)
            }
        case .aqua:
            Pinstripes().opacity(0.96)
        case .leopard:
            UnevenRoundedRectangle(bottomLeadingRadius: 5, bottomTrailingRadius: 5).fill(Color.white.opacity(0.96))
        default:
            Color.clear
        }
    }
}

/// The highlight behind a row under the pointer.
struct HoverHighlight: View {
    let theme: Theme
    var body: some View {
        switch theme.style {
        case .macintosh: Rectangle().fill(Color.black)
        case .platinum: Rectangle().fill(Palette.platinumHighlight)
        case .aqua: Rectangle().fill(Palette.aquaSelection)
        case .leopard: Rectangle().fill(Palette.leopardSelection)
        case .yosemite: Rectangle().fill(Color(nsColor: .selectedContentBackgroundColor))
        case .bigSur: RoundedRectangle(cornerRadius: 5, style: .continuous).fill(Color(nsColor: .selectedContentBackgroundColor))
        default: RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.09))
        }
    }
}

/// A grouped box: the update notice.
struct ThemedCard: ViewModifier {
    @Environment(\.theme) private var theme
    var radius: CGFloat = 14
    /// Liquid Glass only: the update box has a fine rim, the info cards don't (as before looks existed).
    var outlined = false
    func body(content: Content) -> some View {
        switch theme.style {
        case .macintosh:
            content.background(Rectangle().fill(Color.white)).overlay(Rectangle().strokeBorder(Color.black, lineWidth: 1))
        case .platinum:
            // An engraved group box: a dark line with a light one just inside it.
            content.overlay(ZStack {
                Rectangle().strokeBorder(Palette.platinumEngrave, lineWidth: 1)
                Rectangle().strokeBorder(Color.white, lineWidth: 1).padding(1)
            })
        case .aqua:
            content.background(RoundedRectangle(cornerRadius: 5).fill(Color.black.opacity(0.045)))
                .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(Color.black.opacity(0.2), lineWidth: 1))
        case .leopard:
            content.background(RoundedRectangle(cornerRadius: 4).fill(Color.black.opacity(0.05)))
                .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Color.black.opacity(0.14), lineWidth: 1))
        case .yosemite:
            content.background(RoundedRectangle(cornerRadius: 5).fill(Color.primary.opacity(0.04)))
                .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(Color.primary.opacity(0.1), lineWidth: 1))
        case .bigSur:
            content.background(RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(theme.dark ? Color.white.opacity(0.08) : Color.white.opacity(0.55)))
        default:
            if outlined {
                content.background(RoundedRectangle(cornerRadius: radius, style: .continuous).fill(Color.primary.opacity(0.07)))
                    .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(Color.primary.opacity(0.08), lineWidth: 1))
            } else {
                content.background(RoundedRectangle(cornerRadius: radius).fill(Color.primary.opacity(0.07)))
            }
        }
    }
}

extension View {
    func themedCard(radius: CGFloat = 14, outlined: Bool = false) -> some View { modifier(ThemedCard(radius: radius, outlined: outlined)) }
}

// MARK: - Buttons

/// The face of a push button in the chosen era. `prominent` is the default (Return) button.
struct ButtonFace: View {
    let theme: Theme
    var prominent = false
    var pressed = false
    var hovered = false

    var body: some View {
        switch theme.style {
        case .macintosh:
            let shape = RoundedRectangle(cornerRadius: 7)
            shape.fill(pressed ? Color.black : Color.white).overlay(shape.strokeBorder(Color.black, lineWidth: 1))
                .padding(prominent ? 3 : 0)
                .overlay { if prominent { RoundedRectangle(cornerRadius: 10).strokeBorder(Color.black, lineWidth: 2) } }
        case .platinum:
            ZStack {
                Rectangle().fill(pressed ? Color(hex: 0x999999) : Palette.platinum)
                Bevel(raised: !pressed).padding(1)
                RoundedRectangle(cornerRadius: 2).strokeBorder(Color.black, lineWidth: 1)
            }
            .padding(prominent ? 3 : 0)
            .overlay { if prominent { RoundedRectangle(cornerRadius: 4).strokeBorder(Color(hex: 0x555555), lineWidth: 2) } }
        case .aqua:
            Gel(shape: Capsule(), tint: prominent ? .blue : .pearl, pressed: pressed)
        case .leopard:
            let shape = Capsule()
            if prominent {
                Gel(shape: shape, tint: .blue, pressed: pressed)
            } else {
                shape.fill(LinearGradient(colors: [Color.white, Color(hex: 0xE4E4E4)].map { $0.dim(pressed ? 0.85 : 1) },
                                          startPoint: .top, endPoint: .bottom))
                    .overlay(shape.stroke(Color(hex: 0x8E8E8E), lineWidth: 1))
            }
        case .yosemite:
            let shape = RoundedRectangle(cornerRadius: 4, style: .continuous)
            if prominent {
                shape.fill(Palette.yosemiteBlue).opacity(pressed ? 0.8 : 1)
            } else {
                shape.fill(theme.dark ? Color.white.opacity(pressed ? 0.32 : 0.22) : (pressed ? Color(white: 0.88) : .white))
                    .overlay(shape.strokeBorder(Color.black.opacity(theme.dark ? 0 : 0.16), lineWidth: 0.5))
                    .shadow(color: .black.opacity(theme.dark ? 0 : 0.12), radius: 0.5, y: 0.5)
            }
        case .bigSur:
            let shape = RoundedRectangle(cornerRadius: 5, style: .continuous)
            if prominent {
                shape.fill(Color.accentColor).opacity(pressed ? 0.8 : 1)
            } else {
                shape.fill(theme.dark ? Color.white.opacity(pressed ? 0.3 : 0.2) : (pressed ? Color(white: 0.9) : .white))
                    .shadow(color: .black.opacity(theme.dark ? 0 : 0.18), radius: 0.6, y: 0.5)
            }
        default:
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(prominent ? Color.accentColor : Color.primary.opacity(pressed ? 0.2 : (hovered ? 0.14 : 0.1)))
        }
    }

    /// The label colour on this face.
    static func ink(_ theme: Theme, prominent: Bool, pressed: Bool) -> Color {
        switch theme.style {
        case .macintosh: return pressed ? .white : .black
        case .platinum, .aqua, .leopard: return .black          // Aqua's blue default button kept black text
        case .yosemite, .bigSur, .glass, .automatic: return prominent ? .white : .primary
        }
    }
}

/// A check box in the chosen era (on/off settings in the styles that predate switches).
struct Checkbox: View {
    let theme: Theme
    let isOn: Bool

    var body: some View {
        switch theme.style {
        case .macintosh:
            // The first Mac crossed its boxes.
            ZStack {
                Rectangle().fill(Color.white)
                if isOn {
                    Path { p in p.move(to: .init(x: 1, y: 1)); p.addLine(to: .init(x: 11, y: 11)); p.move(to: .init(x: 11, y: 1)); p.addLine(to: .init(x: 1, y: 11)) }
                        .stroke(Color.black, lineWidth: 1)
                }
                Rectangle().strokeBorder(Color.black, lineWidth: 1)
            }
            .frame(width: 12, height: 12)
        case .platinum:
            ZStack {
                Rectangle().fill(Color.white)
                Bevel(raised: false, light: Color(hex: 0xEEEEEE), dark: Color(hex: 0x999999)).padding(1)
                Rectangle().strokeBorder(Color.black, lineWidth: 1)
                if isOn { check.stroke(Color.black, style: StrokeStyle(lineWidth: 2, lineCap: .square)).frame(width: 9, height: 9).offset(x: 1, y: -1) }
            }
            .frame(width: 12, height: 12)
        case .aqua:
            ZStack {
                Gel(shape: RoundedRectangle(cornerRadius: 3), tint: isOn ? .blue : .pearl)
                if isOn { check.stroke(Color.black, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round)).frame(width: 9, height: 8) }
            }
            .frame(width: 14, height: 14)
        case .leopard:
            ZStack {
                if isOn { Gel(shape: RoundedRectangle(cornerRadius: 3), tint: .blue) }
                else {
                    RoundedRectangle(cornerRadius: 3).fill(LinearGradient(colors: [Color(hex: 0xF4F4F4), .white], startPoint: .top, endPoint: .bottom))
                        .overlay(RoundedRectangle(cornerRadius: 3).stroke(Color(hex: 0x8E8E8E), lineWidth: 1))
                }
                if isOn { check.stroke(Color.black, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round)).frame(width: 9, height: 8) }
            }
            .frame(width: 14, height: 14)
        default:
            let shape = RoundedRectangle(cornerRadius: 3.5, style: .continuous)
            ZStack {
                if isOn { shape.fill(Palette.yosemiteBlue) }
                else {
                    shape.fill(theme.dark ? Color.white.opacity(0.2) : .white)
                        .overlay(shape.strokeBorder(Color.black.opacity(theme.dark ? 0 : 0.25), lineWidth: 0.5))
                        .shadow(color: .black.opacity(theme.dark ? 0 : 0.1), radius: 0.5, y: 0.5)
                }
                if isOn { check.stroke(Color.white, style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round)).frame(width: 8, height: 7) }
            }
            .frame(width: 14, height: 14)
        }
    }

    private var check: Path {
        Path { p in
            p.move(to: .init(x: 0, y: 4.5)); p.addLine(to: .init(x: 3.2, y: 8)); p.addLine(to: .init(x: 9, y: 0))
        }
    }
}

/// The face of a round toggle (noise control, Equalizer, Spatial Audio, device icons) in the chosen era.
struct ToggleFace: View {
    let theme: Theme
    let isOn: Bool
    var white = false        // a white "on" in today's style
    var hovered = false
    var size: CGFloat = 40

    var body: some View {
        switch theme.style {
        case .macintosh:
            let shape = RoundedRectangle(cornerRadius: 6)
            shape.fill(isOn ? Color.black : Color.white).overlay(shape.strokeBorder(Color.black, lineWidth: 1))
                .frame(width: size, height: size)
        case .platinum:
            // A bevel button, pushed in while on.
            ZStack {
                Rectangle().fill(isOn ? Color(hex: 0xA8A8A8) : Palette.platinum)
                Bevel(raised: !isOn).padding(1)
                Rectangle().strokeBorder(Color.black, lineWidth: 1)
            }
            .frame(width: size, height: size)
        case .aqua:
            Gel(shape: Circle(), tint: isOn ? .blue : .pearl).frame(width: size, height: size)
        case .leopard:
            Group {
                if isOn { Gel(shape: Circle(), tint: .blue) }
                else {
                    Circle().fill(LinearGradient(colors: [Color.white, Color(hex: 0xE2E2E2)], startPoint: .top, endPoint: .bottom))
                        .overlay(Circle().stroke(Color(hex: 0x8E8E8E), lineWidth: 1))
                }
            }
            .frame(width: size, height: size)
        case .yosemite:
            Group {
                if isOn { Circle().fill(Color.accentColor) }
                else {
                    Circle().fill(theme.dark ? Color.white.opacity(0.16) : Color.white)
                        .overlay(Circle().strokeBorder(Color.black.opacity(theme.dark ? 0 : 0.16), lineWidth: 0.5))
                        .shadow(color: .black.opacity(theme.dark ? 0 : 0.12), radius: 0.5, y: 0.5)
                }
            }
            .frame(width: size, height: size)
        case .bigSur:
            Circle().fill(isOn ? Color.accentColor : Color.primary.opacity(hovered ? 0.16 : 0.1)).frame(width: size, height: size)
        default:
            Circle().fill(isOn ? (white ? Color.white : Color.accentColor) : Color.primary.opacity(hovered ? 0.16 : 0.11))
                .frame(width: size, height: size)
        }
    }

    static func iconColor(_ theme: Theme, isOn: Bool, white: Bool) -> Color {
        switch theme.style {
        case .macintosh: return isOn ? .white : .black
        case .platinum: return .black
        case .aqua, .leopard: return isOn ? .white : Color(white: 0.2)
        case .yosemite, .bigSur: return isOn ? .white : .primary.opacity(0.8)
        default: return isOn ? (white ? .black : .white) : .primary.opacity(0.75)
        }
    }
}
