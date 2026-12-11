import AppKit
import SwiftUI

/// "1st", "2nd", "3rd", "4th" …
func ordinal(_ n: Int) -> String {
    let tens = n % 100
    if (11...13).contains(tens) { return "\(n)th" }
    switch n % 10 {
    case 1: return "\(n)st"
    case 2: return "\(n)nd"
    case 3: return "\(n)rd"
    default: return "\(n)th"
    }
}

/// Your order of preference for outputs or microphones, with automatic switching. Used on the Outputs page and
/// the Microphone page.
struct PriorityEditor: View {
    @ObservedObject var model: Model
    let input: Bool

    var body: some View {
        let list = model.priorities[input]
        let connected = Set((input ? model.inputs : model.pickableOutputs).map(\.uid))
        let current = input ? model.input?.uid : model.output?.uid
        VStack(alignment: .leading, spacing: 0) {
            SettingSwitch(title: "Switch automatically",
                          subtitle: input ? "When a microphone connects or disconnects, use the highest one here that's connected"
                                          : "When an output connects or disconnects, play to the highest one here that's connected",
                          isOn: list.automatic) { model.setAutomatic(input: input, $0) }
            ForEach(Array(list.order.enumerated()), id: \.element.uid) { i, d in
                PriorityRow(rank: i + 1, device: d, connected: connected.contains(d.uid), inUse: current == d.uid,
                            isFirst: i == 0, isLast: i == list.order.count - 1, dimmed: !list.automatic,
                            move: { model.movePriority(input: input, d.uid, by: $0) },
                            forget: { model.forgetDevice(input: input, d.uid) })
            }
            Text(list.automatic
                 ? "Pick another one yourself any time: it stays until something connects or disconnects. New \(input ? "microphones" : "outputs") join at the bottom."
                 : "Turn on to keep your favourite \(input ? "microphone" : "output") in use. macOS switches to whatever connected last.")
                .tfont(11).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 16).padding(.top, 6)
        }
    }
}

struct PriorityRow: View {
    let rank: Int
    let device: KnownDevice
    let connected: Bool
    let inUse: Bool
    let isFirst: Bool
    let isLast: Bool
    var dimmed = false
    let move: (Int) -> Void
    let forget: () -> Void
    @StateObject private var hover = HoverState()
    @Environment(\.theme) private var theme

    var body: some View {
        HStack(spacing: 9) {
            Text("\(rank)")
                .tfont(11, .bold, mono: true)
                .foregroundStyle(rank == 1 && !dimmed ? Color.white : Color.primary.opacity(0.75))
                .frame(width: 20, height: 20)
                .background(Circle().fill(rank == 1 && !dimmed ? theme.accent : Color.primary.opacity(0.1)))
            Image(systemName: device.symbol).tfont(13).foregroundStyle(connected ? Color.primary : Color.secondary).frame(width: 20)
            VStack(alignment: .leading, spacing: 1) {
                Text(device.name).tfont(13).lineLimit(1).foregroundStyle(connected ? Color.primary : Color.secondary)
                Text(status).tfont(11).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 0)
            if !connected && (hover.on || !isFirst && isLast) {
                iconButton("xmark", help: "Forget \(device.name)", action: forget)
            }
            iconButton("chevron.up", help: "Move up", enabled: !isFirst) { move(-1) }
            iconButton("chevron.down", help: "Move down", enabled: !isLast) { move(1) }
        }
        .padding(.horizontal, 16).padding(.vertical, 4)
        .contentShape(Rectangle())
        .onHover { hover.on = $0 }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(ordinal(rank)) choice: \(device.name), \(status)")
        .accessibilityAction(named: "Move up") { if !isFirst { move(-1) } }
        .accessibilityAction(named: "Move down") { if !isLast { move(1) } }
    }

    private var status: String {
        if inUse { return "\(ordinal(rank)) choice · in use" }
        return connected ? "\(ordinal(rank)) choice · connected" : "\(ordinal(rank)) choice · not connected"
    }

    private func iconButton(_ symbol: String, help: String, enabled: Bool = true, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).tfont(10, .semibold)
                .foregroundStyle(Color.primary.opacity(enabled ? (hover.on ? 0.75 : 0.4) : 0.12))
                .frame(width: 20, height: 22).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .help(help)
    }
}

/// Main page › Output: where the sound goes, playing to several outputs at once, and your order of preference.
struct OutputsPage: View {
    @ObservedObject var model: Model

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            DetailHeader(title: "Outputs") { model.page = .main }
            SectionTitle(text: "Play To")
            OutputList(model: model)
            Text(model.pickableOutputs.count > 1
                 ? "Tick more than one to play to all of them at once: two pairs of headphones, or headphones and speakers. Each gets its own volume."
                 : "Connect another output to play to several at once: two pairs of headphones, or headphones and speakers.")
                .tfont(11).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 16).padding(.top, 4).padding(.bottom, 6)
            PanelDivider()
            SectionTitle(text: "Priority")
            PriorityEditor(model: model, input: false)
        }
    }
}

/// The small notice that says when Timbre has switched to your choice after something connected.
final class SwitchNotice {
    static let shared = SwitchNotice()
    private var panel: NSPanel?
    private var hosting: NSHostingView<SwitchNoticeView>?
    private var generation = 0

    func show(title: String, subtitle: String, symbol: String, under anchor: NSRect?) {
        let view = SwitchNoticeView(title: title, subtitle: subtitle, symbol: symbol)
        let size = CGSize(width: 290, height: 56)
        let p = panel ?? make(size: size)
        panel = p
        hosting?.rootView = view
        let screen = NSScreen.screens.first { anchor.map($0.frame.intersects) ?? false } ?? NSScreen.main ?? NSScreen.screens[0]
        let visible = screen.visibleFrame
        var x = (anchor?.midX ?? visible.maxX - size.width / 2 - 12) - size.width / 2
        x = min(max(x, visible.minX + 8), visible.maxX - size.width - 8)
        p.setFrame(NSRect(x: x, y: visible.maxY - size.height - 8, width: size.width, height: size.height), display: true)
        p.alphaValue = 0
        p.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { $0.duration = 0.18; p.animator().alphaValue = 1 }
        generation += 1
        let g = generation
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.2) { [weak self] in
            guard let self, self.generation == g, let p = self.panel else { return }
            NSAnimationContext.runAnimationGroup({ $0.duration = 0.35; p.animator().alphaValue = 0 }) {
                if self.generation == g { p.orderOut(nil) }
            }
        }
    }

    private func make(size: CGSize) -> NSPanel {
        let p = NSPanel(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = true
        p.level = .statusBar
        p.ignoresMouseEvents = true
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        p.isReleasedWhenClosed = false
        let hosting = NSHostingView(rootView: SwitchNoticeView(title: "", subtitle: "", symbol: "speaker.wave.2"))
        hosting.sizingOptions = []
        hosting.frame = NSRect(origin: .zero, size: size)
        hosting.autoresizingMask = [.width, .height]
        self.hosting = hosting
        p.contentView = roundedGlass(around: hosting, cornerRadius: size.height / 2, fallback: .hudWindow)
        return p
    }
}

struct SwitchNoticeView: View {
    let title: String
    let subtitle: String
    let symbol: String

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: symbol).font(.system(size: 17, weight: .medium)).frame(width: 30)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                Text(subtitle).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .combine)
    }
}
