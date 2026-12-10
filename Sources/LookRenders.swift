import AppKit
import SwiftUI

// `Timbre --render-looks <folder>`: every panel look and bar look drawn from the real views with the made-up demo
// data, over a made-up wallpaper, for side-by-side comparisons. The frosted and glass materials can't be drawn off
// screen, so here they're stood in for by a blurred copy of the wallpaper (as in the README art).

extension DevTools {
    @MainActor
    static func renderLooks(dir: String) {
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        for dark in [false, true] {
            for style in PanelStyle.allCases where style != .automatic {
                if dark && style.forcesLight { continue }
                for page in [Page.main, .equalizer, .effects, .advanced] {
                    let model = Model.demo()
                    model.settings.choosePanel(style)
                    model.settings.showPercentages = true
                    model.page = page
                    let pageName = page == .main ? "main" : page == .equalizer ? "equalizer" : page == .effects ? "sound" : "advanced"
                    let name = "panel-\(style.rawValue)-\(pageName)\(dark ? "-dark" : "")"
                    write(LookCanvas(style: style, dark: dark) { RootView(model: model) }, to: "\(dir)/\(name).png")
                }
            }
            for style in BarStyle.allCases where style != .automatic {
                let state = HUDLevel()
                state.level = 10.5 / 16
                state.device = "AirPods Pro"
                write(BarCanvas(style: style, dark: dark, state: state), to: "\(dir)/bar-\(style.rawValue)\(dark ? "-dark" : "").png")
            }
        }
        print("Wrote looks to \(dir)")
    }

    @MainActor
    private static func write<V: View>(_ view: V, to path: String) {
        let renderer = ImageRenderer(content: view)
        renderer.scale = 2
        guard let image = renderer.nsImage, let tiff = image.tiffRepresentation,
              let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) else {
            print("render failed: \(path)"); return
        }
        try? png.write(to: URL(fileURLWithPath: path))
    }
}

/// A stand-in for a window material: the wallpaper behind, blurred and tinted. `space` is the canvas's coordinate
/// space, so the blur lines up with the wallpaper under it.
struct FrostStandIn: View {
    let canvas: CGSize
    let dark: Bool
    var strength = 0.6
    var variant = 1
    var space = "looks"
    var body: some View {
        GeometryReader { g in
            let f = g.frame(in: .named(space))
            Wallpaper(variant: variant).frame(width: canvas.width, height: canvas.height)
                .blur(radius: 22).offset(x: -f.minX, y: -f.minY)
        }
        .overlay((dark ? Color(white: 0.12) : Color(white: 0.96)).opacity(strength))
    }
}

/// One panel look, shrunk to `scale`, as it would sit on a screen: its window shape, material and shadow.
/// The material is drawn at full size behind the shrunk panel, so its blur still lines up with the wallpaper.
struct LookTile: View {
    let style: PanelStyle
    let model: Model
    let scale: CGFloat
    /// How much of the panel shows, in full-size points.
    let height: CGFloat
    let canvas: CGSize
    var variant = 1
    var space = "canvas"

    var body: some View {
        let radius: CGFloat = style == .glass ? 22 : style == .bigSur ? 12 : style == .yosemite ? 5 : 0
        let material = [.glass, .bigSur, .yosemite].contains(style)
        RootView(model: model)
            .frame(width: 320, height: height, alignment: .top)
            .clipped()
            .scaleEffect(scale, anchor: .topLeading)
            .frame(width: 320 * scale, height: height * scale, alignment: .topLeading)
            .background {
                if material {
                    FrostStandIn(canvas: canvas, dark: false, strength: style == .glass ? 0.45 : 0.72, variant: variant, space: space)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: radius * scale, style: .continuous))
            .shadow(color: .black.opacity(style.forcesLight && style != .aqua && style != .leopard ? 0 : 0.35), radius: 14 * scale, y: 8 * scale)
            .environment(\.colorScheme, .light)
    }
}

/// One bar look at full size, as it would sit on a screen.
struct BarTile: View {
    let style: BarStyle
    let state: HUDLevel
    let canvas: CGSize
    var dark = false
    var variant = 1
    var space = "canvas"

    var body: some View {
        let size = style.size
        let radius: CGFloat = style == .tahoe ? 21 : style == .yosemite ? 15 : size.height / 2
        let material = [.tahoe, .yosemite, .segmented].contains(style)
        HUDContent(style: style, state: state)
            .background {
                if material {
                    FrostStandIn(canvas: canvas, dark: dark, strength: style == .yosemite ? 0.62 : 0.4, variant: variant, space: space)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: material ? radius : 0, style: .continuous))
            .shadow(color: .black.opacity(material ? 0.3 : 0), radius: 10, y: 5)
            .environment(\.colorScheme, dark ? .dark : .light)
    }
}

private struct LookCanvas<Content: View>: View {
    let style: PanelStyle
    let dark: Bool
    @ViewBuilder var content: () -> Content

    var body: some View {
        let canvas = CGSize(width: 400, height: 760)
        let radius: CGFloat = style == .glass ? 22 : style == .bigSur ? 12 : style == .yosemite ? 5 : 0
        let material = [.glass, .bigSur, .yosemite].contains(style)
        ZStack(alignment: .top) {
            Wallpaper(variant: 1).frame(width: canvas.width, height: canvas.height)
            content()
                .background { if material { FrostStandIn(canvas: canvas, dark: dark, strength: style == .glass ? 0.45 : 0.72) } }
                .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
                .shadow(color: .black.opacity(style.forcesLight && style != .aqua && style != .leopard ? 0 : 0.35), radius: 14, y: 8)
                .padding(.top, 30)
        }
        .frame(width: canvas.width, height: canvas.height, alignment: .top)
        .coordinateSpace(name: "looks")
        .environment(\.colorScheme, dark ? .dark : .light)
    }
}

private struct BarCanvas: View {
    let style: BarStyle
    let dark: Bool
    let state: HUDLevel

    var body: some View {
        let size = style.size
        let canvas = CGSize(width: max(size.width + 120, 420), height: size.height + 100)
        ZStack {
            Wallpaper(variant: 1).frame(width: canvas.width, height: canvas.height)
            BarTile(style: style, state: state, canvas: canvas, dark: dark, space: "looks")
        }
        .frame(width: canvas.width, height: canvas.height)
        .coordinateSpace(name: "looks")
        .environment(\.colorScheme, dark ? .dark : .light)
    }
}
