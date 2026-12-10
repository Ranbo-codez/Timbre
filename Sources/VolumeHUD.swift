import AppKit
import SwiftUI

/// Where the volume bar appears (Options › Advanced).
enum HUDPosition: String, Codable, CaseIterable {
    case topLeft, topCenter, topRight, middleLeft, center, middleRight, bottomLeft, bottomCenter, bottomRight

    var label: String {
        switch self {
        case .topLeft: return "Top left"
        case .topCenter: return "Top centre"
        case .topRight: return "Top right"
        case .middleLeft: return "Left"
        case .center: return "Centre"
        case .middleRight: return "Right"
        case .bottomLeft: return "Bottom left"
        case .bottomCenter: return "Bottom centre"
        case .bottomRight: return "Bottom right"
        }
    }

    /// 0 = top, 1 = middle, 2 = bottom; 0 = left, 1 = centre, 2 = right.
    var row: Int { (HUDPosition.allCases.firstIndex(of: self) ?? 1) / 3 }
    var column: Int { (HUDPosition.allCases.firstIndex(of: self) ?? 1) % 3 }
    static func at(row: Int, column: Int) -> HUDPosition { allCases[min(max(row, 0), 2) * 3 + min(max(column, 0), 2)] }

    init(from decoder: Decoder) throws {
        self = HUDPosition(rawValue: (try? decoder.singleValueContainer().decode(String.self)) ?? "") ?? .bottomCenter
    }
}

/// A rounded glass backing for a borderless window's content. The rounded, clipping container makes the window
/// itself that shape, so the shadow macOS draws from it is rounded too (no square corners on dark backgrounds).
func roundedGlass(around content: NSView, cornerRadius: CGFloat, fallback: NSVisualEffectView.Material) -> NSView {
    if #available(macOS 26.0, *) {
        let glass = NSGlassEffectView()
        glass.cornerRadius = cornerRadius
        glass.contentView = content
        let clip = NSView()
        clip.wantsLayer = true
        clip.layer?.backgroundColor = NSColor.clear.cgColor
        clip.layer?.cornerRadius = cornerRadius
        clip.layer?.cornerCurve = .continuous
        clip.layer?.masksToBounds = true
        glass.frame = clip.bounds
        glass.autoresizingMask = [.width, .height]
        clip.addSubview(glass)
        return clip
    }
    let fx = NSVisualEffectView()
    fx.material = fallback
    fx.blendingMode = .behindWindow
    fx.state = .active
    fx.wantsLayer = true
    fx.layer?.cornerRadius = cornerRadius
    fx.layer?.cornerCurve = .continuous
    fx.layer?.masksToBounds = true
    content.frame = fx.bounds
    content.autoresizingMask = [.width, .height]
    fx.addSubview(content)
    return fx
}

final class HUDLevel: ObservableObject {
    @Published var level: Double = 1
    @Published var muted = false
    @Published var device = ""
}

/// The bar's content: a speaker and 16 segments, laid out like macOS 27's own volume bar.
struct VolumeHUDView: View {
    @ObservedObject var state: HUDLevel
    @Environment(\.colorScheme) private var scheme

    static let size = CGSize(width: 298, height: 64)
    static let segments = 16

    var body: some View {
        let ink: Color = scheme == .dark ? .white : Color.black.opacity(0.82)
        HStack(spacing: 0) {
            Image(systemName: Self.symbol(level: state.level, muted: state.muted))
                .font(.system(size: 22, weight: .semibold))
                .frame(width: 32, alignment: .leading)
                .padding(.leading, 21)
                .padding(.trailing, 8)
            VolumeSegments(level: state.muted ? 0 : state.level, ink: ink)
                .frame(width: 206, height: 4)
            Spacer(minLength: 0)
        }
        .foregroundStyle(ink)
        .frame(width: Self.size.width, height: Self.size.height)
        .accessibilityElement()
        .accessibilityLabel(state.muted ? "Volume muted" : "Volume \(Int((state.level * 100).rounded())) percent")
    }

    /// The speaker macOS shows for a volume: silent, then one, two or three waves.
    static func symbol(level: Double, muted: Bool) -> String {
        if muted || level <= 0.001 { return "speaker.slash.fill" }
        if level < 0.34 { return "speaker.wave.1.fill" }
        if level < 0.67 { return "speaker.wave.2.fill" }
        return "speaker.wave.3.fill"
    }
}

struct VolumeSegments: View {
    let level: Double
    let ink: Color

    var body: some View {
        GeometryReader { g in
            let count = VolumeHUDView.segments
            let gap: CGFloat = 1.8
            let width = (g.size.width - gap * CGFloat(count - 1)) / CGFloat(count)
            HStack(spacing: gap) {
                ForEach(0..<count, id: \.self) { i in
                    // Each segment is a sixteenth; the one the level ends in fills part-way (⌥⇧ quarter steps).
                    let fill = min(max(level * Double(count) - Double(i), 0), 1)
                    ZStack(alignment: .leading) {
                        Capsule().fill(ink.opacity(0.22))
                        Capsule().fill(ink).frame(width: width * fill)
                    }
                    .frame(width: width)
                }
            }
        }
    }
}

// MARK: - Bar looks

extension BarStyle {
    /// The bar's size in points (for a resolved style).
    var size: CGSize {
        switch resolved {
        case .macintosh: return CGSize(width: 214, height: 52)
        case .platinum: return CGSize(width: 232, height: 50)
        case .aqua, .yosemite: return CGSize(width: 200, height: 200)
        case .tahoe: return CGSize(width: 291, height: 63)
        default: return VolumeHUDView.size
        }
    }
}

/// A speaker drawn from numbers: a box and a cone, and up to three sound waves. Laid out in a 100 × 100 square
/// and scaled to the frame; the waves are stroked into the fill so the whole glyph fills in one colour.
struct SpeakerGlyph: Shape {
    var waves = 3
    var waveWidth: CGFloat = 7

    func path(in rect: CGRect) -> Path {
        let k = min(rect.width, rect.height) / 100
        let ox = rect.midX - 50 * k, oy = rect.midY - 50 * k
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: ox + x * k, y: oy + y * k) }
        var p = Path()
        p.addRoundedRect(in: CGRect(origin: pt(6, 36), size: CGSize(width: 18 * k, height: 28 * k)), cornerSize: CGSize(width: 2 * k, height: 2 * k))
        p.move(to: pt(22, 36)); p.addLine(to: pt(46, 14)); p.addLine(to: pt(46, 86)); p.addLine(to: pt(22, 64)); p.closeSubpath()
        let style = StrokeStyle(lineWidth: waveWidth * k, lineCap: .round)
        for i in 0..<min(max(waves, 0), 3) {
            var arc = Path()
            arc.addArc(center: pt(48, 50), radius: CGFloat(16 + i * 15) * k, startAngle: .degrees(-42), endAngle: .degrees(42), clockwise: false)
            p.addPath(arc.strokedPath(style))
        }
        return p
    }

    /// How many waves macOS draws for a volume: none when silent, then one, two or three.
    static func waves(level: Double, muted: Bool) -> Int {
        if muted || level <= 0.001 { return 0 }
        return level < 0.34 ? 1 : level < 0.67 ? 2 : 3
    }
}

/// The bar's content for each look. The window behind it (glass, frosted, or nothing) comes from VolumeHUD.
struct HUDContent: View {
    let style: BarStyle
    @ObservedObject var state: HUDLevel
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let size = style.size
        Group {
            switch style.resolved {
            case .macintosh: macintosh
            case .platinum: platinum
            case .aqua: aqua
            case .yosemite: yosemite
            case .tahoe: tahoe
            default: VolumeHUDView(state: state)
            }
        }
        .frame(width: size.width, height: size.height)
        .accessibilityElement()
        .accessibilityLabel(state.muted ? "Volume muted" : "Volume \(Int((state.level * 100).rounded())) percent")
    }

    private var shown: Double { state.muted ? 0 : state.level }
    private var waves: Int { SpeakerGlyph.waves(level: state.level, muted: state.muted) }

    /// How much of block `i` of `count` is lit (the last one part-way for ⌥⇧ quarter steps).
    private func lit(_ i: Int, of count: Int) -> CGFloat {
        CGFloat(min(max(shown * Double(count) - Double(i), 0), 1))
    }

    // OS X 10.10 to macOS 15: a 200-point frosted square (the window draws the frost), a speaker above a dark
    // 161 × 8 bar 20 points from the bottom holding 16 blocks 9 × 6 points, as in the brightness square.
    private var yosemite: some View {
        let ink = scheme == .dark ? Color.white.opacity(0.8) : Color.black.opacity(0.8)
        return ZStack(alignment: .topLeading) {
            SpeakerGlyph(waves: waves, waveWidth: 7).fill(ink)
                .frame(width: 112, height: 112)
                .position(x: 106, y: 84.5)
            ZStack(alignment: .topLeading) {
                Rectangle().fill(Color.black.opacity(0.82))
                ForEach(0..<16, id: \.self) { i in
                    Rectangle().fill(Color.white).frame(width: 9 * lit(i, of: 16), height: 6)
                        .offset(x: 1 + CGFloat(i) * 10, y: 1)
                }
            }
            .frame(width: 161, height: 8)
            .offset(x: 19.5, y: 172)
        }
        .frame(width: 200, height: 200, alignment: .topLeading)
    }

    // Mac OS X up to 10.9: a dark, see-through rounded square with a white speaker and a row of white blocks.
    private var aqua: some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 20).fill(Color.black.opacity(0.22))
            SpeakerGlyph(waves: waves, waveWidth: 8).fill(Color.white)
                .shadow(color: .black.opacity(0.35), radius: 2, y: 1)
                .frame(width: 104, height: 104)
                .position(x: 106, y: 84)
            HStack(spacing: 2) {
                ForEach(0..<16, id: \.self) { i in
                    ZStack(alignment: .leading) {
                        Rectangle().fill(Color.black.opacity(0.35))
                        Rectangle().fill(Color.white).frame(width: 8 * lit(i, of: 16))
                    }
                    .frame(width: 8, height: 8)
                }
            }
            .shadow(color: .black.opacity(0.3), radius: 1, y: 1)
            .offset(x: (200 - (16 * 8 + 15 * 2)) / 2, y: 160)
        }
        .frame(width: 200, height: 200, alignment: .topLeading)
    }

    // macOS 26 to 27.1: a 291 × 63 glass box titled with the output, a 220 × 8 slider between a small speaker and
    // a loud one, and 17 dots under it (the same box as that era's brightness pop-up).
    private var tahoe: some View {
        let dark = scheme == .dark
        let ink: Color = dark ? .white : Color.black.opacity(0.85)
        return ZStack(alignment: .topLeading) {
            Text(state.device.isEmpty ? "Sound" : state.device).font(.system(size: 13, weight: .semibold)).foregroundStyle(ink)
                .lineLimit(1).frame(width: 257, alignment: .leading)
                .offset(x: 17, y: 12)
            Image(systemName: state.muted ? "speaker.slash.fill" : "speaker.fill").font(.system(size: 10, weight: .medium)).foregroundStyle(ink)
                .position(x: 20.5, y: 41.75)
            Image(systemName: "speaker.wave.3.fill").font(.system(size: 11, weight: .medium)).foregroundStyle(ink)
                .position(x: 271, y: 41.75)
            ZStack(alignment: .leading) {
                Capsule().fill(Color.black.opacity(dark ? 0.3 : 0.16))
                Capsule().fill(Color.white).frame(width: max(6, 218 * CGFloat(min(max(shown, 0), 1))), height: 6)
                    .padding(.leading, 1)
            }
            .frame(width: 220, height: 8)
            .offset(x: 36, y: 37.75)
            ForEach(0..<17, id: \.self) { i in
                Circle().fill(ink.opacity(0.45)).frame(width: 2, height: 2)
                    .position(x: 37 + CGFloat(i) * (218 / 16), y: 50.75)
            }
        }
        .frame(width: 291, height: 63, alignment: .topLeading)
    }

    // Inspired by Mac OS 8 and 9 (they had no volume bar on screen): a platinum floating window with a sunken
    // progress bar in sixteen parts, filled in the system's lavender.
    private var platinum: some View {
        ZStack(alignment: .topLeading) {
            PanelBackdrop(theme: Theme(style: .platinum))
            SpeakerGlyph(waves: waves, waveWidth: 8).fill(Color.black)
                .frame(width: 24, height: 24)
                .position(x: 26, y: 24)
            ZStack(alignment: .topLeading) {
                Rectangle().fill(Color(hex: 0xEEEEEE))
                Bevel(raised: false, light: .white, dark: Color(hex: 0x777777))
                Rectangle().strokeBorder(Color(hex: 0x444444), lineWidth: 1).padding(1)
                ForEach(0..<16, id: \.self) { i in
                    Rectangle()
                        .fill(LinearGradient(colors: [Color(hex: 0xB5B5F0), Palette.platinumProgress, Color(hex: 0x40409A)],
                                             startPoint: .top, endPoint: .bottom))
                        .frame(width: 9 * lit(i, of: 16), height: 10)
                        .offset(x: 3 + CGFloat(i) * 10, y: 3)
                }
            }
            .frame(width: 165, height: 16)
            .offset(x: 48, y: 16)
        }
        .frame(width: 232, height: 50, alignment: .topLeading)
    }

    // Inspired by the first Macintosh (it set the volume in the Control Panel, with no bar on screen): a
    // black-and-white dialog box with its double frame, a one-bit speaker, and sixteen boxes that fill in black.
    private var macintosh: some View {
        ZStack(alignment: .topLeading) {
            Rectangle().fill(Color.white)
            Rectangle().strokeBorder(Color.black, lineWidth: 1)
            Rectangle().strokeBorder(Color.black, lineWidth: 2).padding(3)
            SpeakerGlyph(waves: waves, waveWidth: 9).fill(Color.black)
                .frame(width: 22, height: 22)
                .position(x: 26, y: 26)
            ForEach(0..<16, id: \.self) { i in
                ZStack(alignment: .leading) {
                    Rectangle().fill(Color.black).frame(width: 9 * lit(i, of: 16))
                    Rectangle().strokeBorder(Color.black, lineWidth: 1)
                }
                .frame(width: 9, height: 14)
                .offset(x: 44 + CGFloat(i) * 10, y: 19)
            }
        }
        .frame(width: 214, height: 52, alignment: .topLeading)
    }
}

/// A frosted backing (the macOS 10.10–15 bar) with rounded corners.
func roundedFrost(around content: NSView, cornerRadius: CGFloat) -> NSView {
    let fx = NSVisualEffectView()
    fx.material = .popover
    fx.blendingMode = .behindWindow
    fx.state = .active
    fx.wantsLayer = true
    fx.layer?.cornerRadius = cornerRadius
    fx.layer?.masksToBounds = true
    content.frame = fx.bounds
    content.autoresizingMask = [.width, .height]
    fx.addSubview(content)
    return fx
}

/// A see-through backing: the content draws its own surface.
func clearBacking(around content: NSView) -> NSView {
    let v = NSView()
    v.wantsLayer = true
    v.layer?.backgroundColor = NSColor.clear.cgColor
    content.frame = v.bounds
    content.autoresizingMask = [.width, .height]
    v.addSubview(content)
    return v
}

/// Shows the volume bar for a moment after each press.
final class VolumeHUD {
    static let shared = VolumeHUD()

    private let state = HUDLevel()
    private var panel: NSPanel?
    private var panelStyle: BarStyle?
    private var generation = 0
    /// The look to draw: the one chosen in Options › Advanced › Look, unless a test sets its own.
    var styleOverride: BarStyle?
    private var style: BarStyle { styleOverride ?? TimbreSettings.current.barStyle }
    static let visibleFor: TimeInterval = 1.5

    var isVisible: Bool { (panel?.isVisible ?? false) && (panel?.alphaValue ?? 0) > 0 }
    var frame: NSRect? { panel?.frame }
    var level: Double { state.level }

    /// Shows the bar (fading in if it was hidden) and keeps it up for a moment after the last call.
    func show(level: Double, muted: Bool, device: String = "", position: HUDPosition) {
        let look = style.resolved
        if panelStyle != look, let old = panel {   // the look changed: build the window again
            old.orderOut(nil)
            panel = nil
        }
        let panel = self.panel ?? makePanel(look)
        self.panel = panel
        panelStyle = look
        state.level = level
        state.muted = muted
        state.device = device

        // The screen with the pointer: where you're looking.
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main ?? NSScreen.screens[0]
        let target = Self.frame(in: screen.visibleFrame, position: position, size: look.size)
        let moved = panel.frame != target
        if moved { panel.setFrame(target, display: false) }

        generation += 1
        let mine = generation
        if !panel.isVisible {
            panel.alphaValue = 0
            panel.orderFrontRegardless()
            panel.display()
            panel.invalidateShadow()
        } else if moved {
            panel.invalidateShadow()
        }
        // Fade in, or back up if it was already fading out.
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.18
            ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
            panel.animator().alphaValue = 1
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.visibleFor) { [weak self] in
            guard let self, self.generation == mine else { return }
            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = 0.35
                panel.animator().alphaValue = 0
            }, completionHandler: { [weak self] in
                guard let self, self.generation == mine else { return }
                panel.orderOut(nil)
            })
        }
    }

    func hide() {
        generation += 1
        panel?.orderOut(nil)
    }

    static func frame(in visible: NSRect, position: HUDPosition, size: CGSize = VolumeHUDView.size) -> NSRect {
        let x: CGFloat, y: CGFloat
        switch position.column {
        case 0: x = visible.minX + 10
        case 1: x = visible.midX - size.width / 2
        default: x = visible.maxX - size.width - 10
        }
        switch position.row {
        case 0: y = visible.maxY - size.height - 8      // just under the menu bar
        case 1: y = visible.midY - size.height / 2
        default: y = visible.minY + 60                  // clear of the Dock
        }
        return NSRect(x: x.rounded(), y: y.rounded(), width: size.width, height: size.height)
    }

    private func makePanel(_ look: BarStyle) -> NSPanel {
        let size = look.size
        let p = NSPanel(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless, .nonactivatingPanel],
                        backing: .buffered, defer: false)
        p.isOpaque = false
        p.backgroundColor = .clear
        // The classic and Aqua looks draw their own edges (and, for the first Mac, no soft shadow at all).
        p.hasShadow = ![.macintosh, .platinum, .aqua].contains(look)
        p.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.overlayWindow)))
        p.ignoresMouseEvents = true
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        p.isReleasedWhenClosed = false
        p.hidesOnDeactivate = false
        p.animationBehavior = .none

        let hosting = NSHostingView(rootView: HUDContent(style: look, state: state))
        hosting.sizingOptions = []
        hosting.frame = NSRect(origin: .zero, size: size)
        hosting.autoresizingMask = [.width, .height]
        switch look {
        case .tahoe: p.contentView = roundedGlass(around: hosting, cornerRadius: 21, fallback: .hudWindow)
        case .yosemite: p.contentView = roundedFrost(around: hosting, cornerRadius: 15)
        case .macintosh, .platinum, .aqua: p.contentView = clearBacking(around: hosting)
        default: p.contentView = roundedGlass(around: hosting, cornerRadius: size.height / 2, fallback: .hudWindow)
        }
        return p
    }
}
