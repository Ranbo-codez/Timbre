import SwiftUI

// MARK: - Building blocks

/// Hover state kept in an ObservableObject: @State is a compiler macro in this SDK and the
/// Command Line Tools don't ship the SwiftUI macro plugin.
final class HoverState: ObservableObject { @Published var on = false }


/// Thin track, blue fill, white capsule knob, like the Control Center slider.
struct PanelSlider: View {
    var value: Double
    var onChange: (Double) -> Void
    var tint: Color = .accentColor
    var leading = "speaker.fill"
    var trailing = "speaker.wave.3.fill"
    /// Makes the leading icon a button (the speaker mutes).
    var onLeadingTap: (() -> Void)? = nil
    var compact = false

    private var knob: CGSize { compact ? CGSize(width: 30, height: 19) : CGSize(width: 38, height: 24) }

    var body: some View {
        HStack(spacing: 10) {
            if !leading.isEmpty {
                if let onLeadingTap {
                    Button(action: onLeadingTap) {
                        Image(systemName: leading).font(.system(size: 12)).foregroundStyle(.secondary).frame(width: 16, height: 20).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Mute")
                } else {
                    Image(systemName: leading).font(.system(size: 12)).foregroundStyle(.secondary).frame(width: 16)
                }
            }
            GeometryReader { geo in
                let travel = max(geo.size.width - knob.width, 1)
                let x = knob.width / 2 + travel * min(max(value, 0), 1)
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.primary.opacity(0.16)).frame(height: compact ? 4 : 6)
                    Capsule().fill(tint).frame(width: x, height: compact ? 4 : 6)
                    Capsule()
                        .fill(Color.white)
                        .frame(width: knob.width, height: knob.height)
                        .shadow(color: .black.opacity(0.28), radius: 2, y: 1)
                        .offset(x: x - knob.width / 2)
                }
                .frame(height: knob.height)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0).onChanged { g in
                    onChange(min(max((g.location.x - knob.width / 2) / travel, 0), 1))
                })
            }
            .frame(height: knob.height)
            if !trailing.isEmpty {
                Image(systemName: trailing).font(.system(size: 15)).foregroundStyle(.secondary).frame(width: 18)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityValue("\(Int((value * 100).rounded())) percent")
        .accessibilityAdjustableAction { d in
            onChange(min(max(value + (d == .increment ? 0.0625 : -0.0625), 0), 1))
        }
    }
}

/// A full-width row with a hover highlight, used for headers and list items.
struct HoverRow<Content: View>: View {
    var action: () -> Void
    @ViewBuilder var content: () -> Content
    @StateObject private var hover = HoverState()

    var body: some View {
        Button(action: action) {
            content()
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(hover.on ? 0.09 : 0)))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover.on = $0 }
        .padding(.horizontal, 6)
    }
}

struct HeaderRow: View {
    let title: String
    var subtitle: String?
    var chevron = true
    var trailing: String? = nil
    var action: () -> Void

    var body: some View {
        HoverRow(action: action) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.system(size: 13, weight: .bold)).lineLimit(1)
                    if let subtitle {
                        Text(subtitle).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                Spacer(minLength: 8)
                if let trailing {
                    Text(trailing).font(.system(size: 11, weight: .medium).monospacedDigit()).foregroundStyle(.secondary)
                }
                if chevron {
                    Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold)).foregroundStyle(.secondary)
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

    private var fill: Color {
        guard isOn else { return Color.primary.opacity(hover.on ? 0.16 : 0.11) }
        return style == .white ? .white : .accentColor
    }
    private var iconColor: Color {
        guard isOn else { return .primary.opacity(0.75) }
        return style == .white ? .black : .white
    }

    var body: some View {
        Button(action: action) {
            VStack(spacing: 5) {
                ZStack {
                    Circle().fill(fill).frame(width: 40, height: 40)
                    if busy {
                        Spinner(size: 16)
                    } else {
                        Image(systemName: symbol).font(.system(size: 16, weight: .medium)).foregroundStyle(iconColor)
                    }
                }
                VStack(spacing: 0) {
                    Text(title).font(.system(size: 11.5, weight: .semibold)).lineLimit(2).minimumScaleFactor(0.85)
                        .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                    Text(status ?? (isOn ? "On" : "Off")).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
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

/// An on/off switch drawn in SwiftUI (matches the panel, and renders in snapshots).
struct PanelSwitch: View {
    let isOn: Bool
    let action: (Bool) -> Void

    var body: some View {
        Button { action(!isOn) } label: {
            ZStack(alignment: isOn ? .trailing : .leading) {
                Capsule().fill(isOn ? Color.accentColor : Color.primary.opacity(0.2))
                Circle().fill(Color.white)
                    .shadow(color: .black.opacity(0.25), radius: 1.5, y: 0.5)
                    .padding(2)
            }
            .frame(width: 36, height: 21)
            .animation(.easeOut(duration: 0.15), value: isOn)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(.isToggle)
        .accessibilityValue(isOn ? "On" : "Off")
    }
}

/// A small capsule button in the panel's style.
struct PillButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 11.5, weight: .semibold))
            .padding(.horizontal, 12).padding(.vertical, 5)
            .background(Capsule().fill(Color.primary.opacity(configuration.isPressed ? 0.22 : 0.13)))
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

struct PanelDivider: View {
    var body: some View {
        Rectangle().fill(Color.primary.opacity(0.12)).frame(height: 1).padding(.horizontal, 16).padding(.vertical, 6)
    }
}

struct SectionTitle: View {
    let text: String
    var body: some View {
        Text(text).font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
            .padding(.horizontal, 16).padding(.top, 6).padding(.bottom, 2)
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
                    if busy { Spinner(size: 10) }
                    else { Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).opacity(checked ? 1 : 0) }
                }
                .frame(width: 14)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.system(size: 13)).lineLimit(1)
                    if let subtitle { Text(subtitle).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(2) }
                }
                Spacer(minLength: 0)
            }
        }
    }
}

struct DetailHeader: View {
    let title: String
    let back: () -> Void
    var body: some View {
        HStack(spacing: 6) {
            Button(action: back) {
                Image(systemName: "chevron.left").font(.system(size: 12, weight: .bold))
                    .frame(width: 26, height: 26)
                    .background(Circle().fill(Color.primary.opacity(0.1)))
            }
            .buttonStyle(.plain)
            Text(title).font(.system(size: 13, weight: .bold)).lineLimit(1)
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

/// A device's icon in a circle: blue when it's the one in use, like Control Center's sound menu.
struct DeviceIcon: View {
    let symbol: String
    let active: Bool
    var size: CGFloat = 28

    var body: some View {
        ZStack {
            Circle().fill(active ? Color.accentColor : Color.primary.opacity(0.11)).frame(width: size, height: size)
            Image(systemName: symbol)
                .font(.system(size: size * 0.46, weight: .medium))
                .foregroundStyle(active ? Color.white : Color.primary.opacity(0.8))
        }
    }
}

/// A round tick at the end of an output row: tick several to play to all of them at once.
struct GroupTick: View {
    let on: Bool
    let action: () -> Void
    @StateObject private var hover = HoverState()

    var body: some View {
        Button(action: action) {
            ZStack {
                Circle().strokeBorder(Color.primary.opacity(on ? 0 : (hover.on ? 0.55 : 0.32)), lineWidth: 1.2)
                    .background(Circle().fill(on ? Color.accentColor : Color.clear))
                if on { Image(systemName: "checkmark").font(.system(size: 9, weight: .bold)).foregroundStyle(.white) }
            }
            .frame(width: 18, height: 18)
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
                    else {
                        Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).opacity(active ? 1 : 0).frame(width: 14)
                    }
                    VStack(alignment: .leading, spacing: 1) {
                        Text(device.name).font(.system(size: 13)).lineLimit(1)
                        if let subtitle { Text(subtitle).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1) }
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
                Text(title).font(.system(size: 13))
                Spacer()
                Text(text).font(.system(size: 11, weight: .medium).monospacedDigit()).foregroundStyle(.secondary)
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
        Text(text).font(.system(size: 11)).foregroundStyle(color).fixedSize(horizontal: false, vertical: true)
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
            Image(systemName: symbol).font(.system(size: 13)).foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 0) {
                Text("\(level)%").font(.system(size: 12, weight: .semibold).monospacedDigit())
                    .foregroundStyle(level <= 20 ? Color.red : Color.primary)
                if let label { Text(label).font(.system(size: 9.5)).foregroundStyle(.secondary) }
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

    var body: some View {
        GeometryReader { g in
            let points = EQ.curve(sections, points: 120)
            let w = g.size.width, h = g.size.height
            let y = { (db: Double) -> CGFloat in h / 2 - CGFloat(db / 15) * (h / 2) }
            let x = { (f: Double) -> CGFloat in CGFloat(log10(f / 20) / 3) * w }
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
                fill.fill(LinearGradient(colors: [Color.accentColor.opacity(0.32), Color.accentColor.opacity(0.04)], startPoint: .top, endPoint: .bottom))
                line.stroke(on ? Color.accentColor : Color.secondary, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
            }
        }
        .accessibilityHidden(true)
    }
}

/// One equalizer band: a vertical slider from −12 to +12 dB.
struct BandSlider: View {
    let gain: Double
    let label: String
    let onChange: (Double) -> Void

    var body: some View {
        VStack(spacing: 4) {
            Text(gain == 0 ? "0" : String(format: "%+.0f", gain)).font(.system(size: 9.5, weight: .medium).monospacedDigit())
                .foregroundStyle(.secondary).frame(height: 12)
            GeometryReader { g in
                let h = g.size.height, knob: CGFloat = 14
                let travel = h - knob
                let pos = CGFloat((gain - EQ.range.lowerBound) / (EQ.range.upperBound - EQ.range.lowerBound))
                let yKnob = knob / 2 + travel * (1 - pos)
                ZStack(alignment: .top) {
                    Capsule().fill(Color.primary.opacity(0.14)).frame(width: 4)
                    // Fill from the 0 dB line to the knob.
                    let mid = knob / 2 + travel / 2
                    Capsule().fill(Color.accentColor).frame(width: 4, height: abs(yKnob - mid)).offset(y: min(yKnob, mid))
                    Circle().fill(Color.white).frame(width: knob, height: knob)
                        .shadow(color: .black.opacity(0.3), radius: 1.5, y: 0.5)
                        .offset(y: yKnob - knob / 2)
                }
                .frame(maxWidth: .infinity)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0).onChanged { v in
                    let p = 1 - min(max((v.location.y - knob / 2) / travel, 0), 1)
                    onChange(EQ.range.lowerBound + Double(p) * (EQ.range.upperBound - EQ.range.lowerBound))
                })
                .onTapGesture(count: 2) { onChange(0) }
            }
            Text(label).font(.system(size: 9.5, weight: .medium)).foregroundStyle(.secondary)
        }
        .frame(width: 26)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(label) hertz")
        .accessibilityValue(String(format: "%+.1f decibels", gain))
        .accessibilityAdjustableAction { d in onChange(gain + (d == .increment ? 1 : -1)) }
    }
}

// MARK: - Root

final class HeightBox: ObservableObject { @Published var natural: CGFloat = 0 }

struct RootView: View {
    @ObservedObject var model: Model
    @StateObject private var box = HeightBox()

    private var page: some View {
        Group {
            switch model.page {
            case .main: MainPage(model: model)
            case .output(let uid): OutputPage(model: model, uid: uid)
            case .input: InputPage(model: model)
            case .equalizer: EqualizerPage(model: model)
            case .spatial: SpatialPage(model: model)
            case .effects: SoundPage(model: model)
            case .headphones: HeadphonesPage(model: model)
            case .options: OptionsPage(model: model)
            case .advanced: AdvancedPage(model: model)
            case .updates: UpdatesPage(model: model)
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
            PanelDivider().padding(.top, 4)
            SectionTitle(text: "Output")
            OutputList(model: model)
            if model.settings.showMicrophone && !model.inputs.isEmpty {
                PanelDivider()
                InputSection(model: model)
            }
            PanelDivider()
            HStack(spacing: 0) {
                HoverRow(action: { model.openSoundSettings() }) {
                    Text("Sound Settings…").font(.system(size: 13))
                }
                Button { model.page = .options } label: {
                    Image(systemName: "gearshape").font(.system(size: 13)).foregroundStyle(.secondary)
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

func percent(_ v: Double, _ settings: TimbreSettings) -> String? {
    settings.showPercentages ? "\(Int((v * 100).rounded()))%" : nil
}

struct OutputSection: View {
    @ObservedObject var model: Model

    var body: some View {
        let name = model.isGrouped ? groupName : (model.output?.name ?? "No Output")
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
                            Image(systemName: d.symbol).font(.system(size: 11)).foregroundStyle(.secondary).frame(width: 16)
                            Text(d.name).font(.system(size: 11.5)).lineLimit(1).frame(width: 92, alignment: .leading)
                            if model.isDemo || AudioSystem.hasVolume(d.id) {
                                PanelSlider(value: model.memberVolumes[uid] ?? model.volume, onChange: { model.setMemberVolume(uid, $0) },
                                            leading: "", trailing: "", compact: true)
                            } else {
                                Text("Fixed volume").font(.system(size: 11)).foregroundStyle(.secondary)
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

    private var groupName: String {
        let names = model.group.compactMap { model.device($0)?.name }
        return names.count == 2 ? "\(names[0]) + \(names[1])" : "\(names.count) Outputs"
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
            HeaderRow(title: model.input?.name ?? "No Microphone", subtitle: "Microphone",
                      trailing: percent(model.inputMuted ? 0 : model.inputVolume, model.settings)) { model.page = .input }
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
                RoundToggle(title: "Spatial Audio", symbol: "person.wave.2.fill", isOn: s.spatial != .off,
                            status: s.spatial.label) {
                    model.setSpatial(s.spatial == .off ? (model.headTrackingAvailable ? .headTracked : .fixed) : .off)
                }
                RoundToggle(title: "Boost", symbol: "plus.circle.fill", isOn: s.volumeBoost > 0.05,
                            status: s.volumeBoost > 0.05 ? String(format: "+%.0f dB", s.volumeBoost) : "Off") {
                    model.updateSound { $0.volumeBoost = $0.volumeBoost > 0.05 ? 0 : 6 }
                }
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
            Text(why).font(.system(size: 11)).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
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
                        Text(d.isMultiOutput ? "Playing to \(model.group.count) outputs" : d.name).font(.system(size: 13, weight: .semibold))
                        Text(details(d)).font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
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
                    HoverRow(action: { model.choose(d) }) { Text("Play Sound Here").font(.system(size: 13)) }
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
            Text(k).font(.system(size: 12))
            Spacer()
            Text(v).font(.system(size: 12).monospacedDigit()).foregroundStyle(.secondary)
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
                    let on = s.eqOn && EQ.preset(matching: s.eqGains)?.id == p.id
                    Button { model.choosePreset(p) } label: {
                        Text(p.name).font(.system(size: 11, weight: .medium)).lineLimit(1).minimumScaleFactor(0.8)
                            .frame(maxWidth: .infinity).frame(height: 26)
                            .foregroundStyle(on ? Color.white : Color.primary)
                            .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(on ? Color.accentColor : Color.primary.opacity(0.08)))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(on ? .isSelected : [])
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
    var body: some View {
        Text("BETA").font(.system(size: 9, weight: .bold)).tracking(0.6)
            .padding(.horizontal, 6).padding(.vertical, 2)
            .foregroundStyle(Color.accentColor)
            .background(Capsule().fill(Color.accentColor.opacity(0.16)))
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
            Note(s.isActive ? statusText : "With everything off, Timbre doesn't touch your sound at all.")
            if s.isActive {
                HoverRow(action: { model.updateSound { $0 = SoundSettings() } }) {
                    Text("Turn Everything Off").font(.system(size: 13))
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
                    Text("More Settings in Bluetooth…").font(.system(size: 13))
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
                Text("Open at Login").font(.system(size: 13))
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
                    Text("Quit Timbre").font(.system(size: 13))
                    Spacer()
                    Text("Version \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev")")
                        .font(.system(size: 11)).foregroundStyle(.secondary)
                }
            }
        }
    }
}
