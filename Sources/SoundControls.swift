import AppKit
import SwiftUI

/// Small observable boxes for view state (this toolchain's @State doesn't survive the panel's hosting view).
final class PodState: ObservableObject {
    @Published var hovered = false
    @Published var hoveredMode: SpatialMode?
}

final class PressState: ObservableObject {
    @Published var adjusting = false
    @Published var pressed = false
    var startLevel: Double = 0
    var lastStep: Int = 0
    var moved = false
    var timer: DispatchWorkItem?
}

/// The trackpad's click feel for each step (Force Touch trackpads only, and only while a finger is on it).
enum Haptics {
    static func step() { NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now) }
    static func edge() { NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now) }
}

/// Spatial Audio on the home page. Off, it's one round button. On, pointing at it opens a pod with Fixed and Head
/// Tracked: click one to switch, click the lit one to turn Spatial Audio off. Move away and it closes into one
/// button showing the mode.
struct SpatialPod: View {
    @ObservedObject var model: Model
    @StateObject private var state = PodState()
    @Environment(\.theme) private var theme
    static let circle: CGFloat = 40
    /// A person with arrows either side: the sound stays put while your head turns. (Older macOS lacks it.)
    static let headTrackedSymbol = NSImage(systemSymbolName: "person.and.arrow.left.and.arrow.right.outward", accessibilityDescription: nil) != nil
        ? "person.and.arrow.left.and.arrow.right.outward" : "rotate.3d"

    private var mode: SpatialMode { model.sound.spatial }
    private var open: Bool { (state.hovered || model.previewPodOpen) && mode != .off }

    var body: some View {
        VStack(spacing: 5) {
            ZStack {
                if open {
                    pod.transition(.scale(scale: 0.6).combined(with: .opacity))
                } else {
                    single.transition(.opacity)
                }
            }
            .frame(height: Self.circle)
            .animation(.spring(response: 0.28, dampingFraction: 0.82), value: open)
            VStack(spacing: 0) {
                Text("Spatial Audio").tfont(11.5, .semibold).lineLimit(2).minimumScaleFactor(0.85)
                    .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                Text((open ? state.hoveredMode : nil)?.label ?? mode.label).tfont(11).foregroundStyle(.secondary).lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
        .onHover { state.hovered = $0; if !$0 { state.hoveredMode = nil } }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Spatial Audio")
        .accessibilityValue(mode.label)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { toggle() }
        .accessibilityAction(named: "Fixed") { model.setSpatial(.fixed) }
        .accessibilityAction(named: "Head Tracked") { if model.headTrackingAvailable { model.setSpatial(.headTracked) } }
        .accessibilityAction(named: "Off") { model.setSpatial(.off) }
    }

    /// Off (or not pointed at): one button with the mode's symbol.
    private var single: some View {
        Button(action: toggle) {
            ZStack {
                ToggleFace(theme: theme, isOn: mode != .off, hovered: state.hovered)
                Image(systemName: mode == .off ? "person.wave.2.fill" : Self.symbol(mode)).tfont(16, .medium)
                    .foregroundStyle(ToggleFace.iconColor(theme, isOn: mode != .off, white: false))
            }
        }
        .buttonStyle(.plain)
        .help("Spatial Audio. Turn it on, then point at it to choose Fixed or Head Tracked.")
    }

    /// On and pointed at: the two modes side by side in a capsule.
    private var pod: some View {
        HStack(spacing: 4) {
            option(.fixed, enabled: true)
            option(.headTracked, enabled: model.headTrackingAvailable)
        }
        .padding(3)
        .background(Capsule().fill(theme.style == .glass ? Color.primary.opacity(0.09) : theme.faint))
        .overlay(Capsule().strokeBorder(theme.isClassic ? Color.black : Color.clear, lineWidth: 1))
    }

    private func option(_ m: SpatialMode, enabled: Bool) -> some View {
        Button {
            model.setSpatial(mode == m ? .off : m)
        } label: {
            ZStack {
                ToggleFace(theme: theme, isOn: mode == m, hovered: state.hoveredMode == m, size: Self.circle - 6)
                Image(systemName: Self.symbol(m)).tfont(14, .medium)
                    .foregroundStyle(ToggleFace.iconColor(theme, isOn: mode == m, white: false))
            }
            .opacity(enabled ? 1 : 0.35)
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .onHover { if $0 { state.hoveredMode = m } else if state.hoveredMode == m { state.hoveredMode = nil } }
        .help(enabled ? (mode == m ? "\(m.label): click to turn Spatial Audio off" : m.label)
                      : "Head Tracked needs AirPods or Beats that track your head")
    }

    private func toggle() {
        model.setSpatial(mode == .off ? (model.headTrackingAvailable ? .headTracked : .fixed) : .off)
    }

    static func symbol(_ m: SpatialMode) -> String {
        switch m {
        case .off: return "person.wave.2.fill"
        case .fixed: return "person.wave.2.fill"
        case .headTracked: return SpatialPod.headTrackedSymbol
        }
    }
}

/// Boost on the home page. Click to turn it on or off. Press and hold, then drag up or right for more and down or
/// left for less: one decibel a step, with a click on the trackpad for each.
struct BoostButton: View {
    @ObservedObject var model: Model
    @StateObject private var press = PressState()
    @StateObject private var hover = HoverState()
    @Environment(\.theme) private var theme
    static let maxDB = 12
    static let holdDelay = 0.35
    static let pointsPerStep: CGFloat = 9

    private var level: Double { model.sound.volumeBoost }
    private var isOn: Bool { level > 0.05 }

    var body: some View {
        VStack(spacing: 5) {
            ZStack {
                ToggleFace(theme: theme, isOn: isOn, hovered: hover.on || press.pressed)
                Image(systemName: "plus.circle.fill").tfont(16, .medium)
                    .foregroundStyle(ToggleFace.iconColor(theme, isOn: isOn, white: false))
                if press.adjusting || model.previewBoostMeter { meter.offset(y: -54).transition(.scale(scale: 0.8, anchor: .bottom).combined(with: .opacity)) }
            }
            .frame(height: 40)
            .zIndex(1)
            VStack(spacing: 0) {
                Text("Boost").tfont(11.5, .semibold).lineLimit(1)
                Text(isOn ? String(format: "+%.0f dB", level) : "Off").tfont(11).foregroundStyle(.secondary).lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
        .onHover { hover.on = $0 }
        .gesture(DragGesture(minimumDistance: 0).onChanged(changed).onEnded(ended))
        .animation(.easeOut(duration: 0.15), value: press.adjusting)
        .help("Click to turn Boost on or off. Press and hold, then drag, to set how much.")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Boost")
        .accessibilityValue(isOn ? String(format: "plus %.0f decibels", level) : "Off")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { toggle() }
        .accessibilityAdjustableAction { dir in
            set(Int(level.rounded()) + (dir == .increment ? 1 : -1))
        }
    }

    /// The level while adjusting: twelve steps, filled up to the current one.
    private var meter: some View {
        VStack(spacing: 4) {
            Text(isOn ? String(format: "+%.0f dB", level) : "Off").tfont(12, .semibold, mono: true)
            HStack(spacing: 2) {
                ForEach(1...Self.maxDB, id: \.self) { i in
                    RoundedRectangle(cornerRadius: theme.isClassic ? 0 : 1.5)
                        .fill(Double(i) <= level + 0.01 ? theme.accent : Color.primary.opacity(0.15))
                        .frame(width: 5, height: 10)
                }
            }
        }
        .padding(.horizontal, 10).padding(.vertical, 7)
        .background {
            if theme.style == .glass || theme.style == .bigSur {
                RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.regularMaterial)
                    .shadow(color: .black.opacity(0.18), radius: 8, y: 3)
            } else {
                ButtonFace(theme: theme)
            }
        }
        .fixedSize()
        .allowsHitTesting(false)
    }

    private func changed(_ v: DragGesture.Value) {
        if !press.pressed {
            press.pressed = true
            press.moved = false
            press.startLevel = level
            let work = DispatchWorkItem { [press] in
                guard press.pressed, !press.moved else { return }
                press.adjusting = true
                press.startLevel = level
                press.lastStep = Int(level.rounded())
                Haptics.step()
            }
            press.timer = work
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.holdDelay, execute: work)
        }
        let travel = v.translation.width - v.translation.height       // right or up is more
        if !press.adjusting {
            if abs(v.translation.width) > 6 || abs(v.translation.height) > 6 { press.moved = true }
            return
        }
        set(Int((press.startLevel + Double(travel / Self.pointsPerStep)).rounded()))
    }

    private func ended(_ v: DragGesture.Value) {
        press.timer?.cancel()
        if !press.adjusting && !press.moved { toggle() }
        press.pressed = false
        press.adjusting = false
    }

    private func set(_ step: Int) {
        let s = min(max(step, 0), Self.maxDB)
        guard s != press.lastStep || Double(s) != level.rounded() else { return }
        if s != press.lastStep { (s == 0 || s == Self.maxDB) ? Haptics.edge() : Haptics.step() }
        press.lastStep = s
        model.updateSound { $0.volumeBoost = Double(s) }
    }

    private func toggle() {
        let remembered = UserDefaults.standard.double(forKey: "boost.lastLevel")
        if isOn { if !model.isDemo { UserDefaults.standard.set(level, forKey: "boost.lastLevel") } }
        model.updateSound { $0.volumeBoost = isOn ? 0 : (remembered > 0.5 ? remembered : 6) }
    }
}
