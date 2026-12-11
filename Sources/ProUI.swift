import AppKit
import SwiftUI

/// Main page › Sound Pro: every device's settings, the way Audio MIDI Setup has them, plus combining microphones.
struct ProPage: View {
    @ObservedObject var model: Model

    var body: some View {
        let _ = model.proRevision
        VStack(alignment: .leading, spacing: 0) {
            DetailHeader(title: "Sound Pro") { model.page = .main }
            SectionTitle(text: "Outputs")
            ForEach(model.outputs) { d in row(d, input: false) }
            PanelDivider().padding(.top, 4)
            SectionTitle(text: "Microphones and Inputs")
            ForEach(model.inputs) { d in row(d, input: true) }
            PanelDivider().padding(.top, 4)
            SectionTitle(text: "Combine")
            HeaderRow(title: "Combine Microphones", subtitle: "Record from several at once, as one device") { model.page = .combine }
            HeaderRow(title: "Play to Several Outputs", subtitle: "Tick them in the output list") { model.page = .outputs }
            PanelDivider().padding(.top, 4)
            HoverRow(action: { NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Utilities/Audio MIDI Setup.app")) }) {
                Text("Open Audio MIDI Setup…").tfont(13)
            }
        }
        .onAppear { model.refreshDevices() }
    }

    private func row(_ d: AudioDevice, input: Bool) -> some View {
        HeaderRow(title: d.name, subtitle: ProDevicePage.summary(d, input: input, demo: model.isDemo)) {
            model.page = .proDevice(d.uid, input: input)
        }
    }
}

/// Sound Pro › one device: sample rate, bit depth, source, clock, channel volumes, left and right, timing.
struct ProDevicePage: View {
    @ObservedObject var model: Model
    let uid: String
    let input: Bool

    var body: some View {
        let _ = model.proRevision
        let d = (input ? model.inputs : model.outputs).first { $0.uid == uid } ?? model.device(uid)
        VStack(alignment: .leading, spacing: 0) {
            DetailHeader(title: d?.name ?? "Device") { model.page = .pro }
            if let d { content(d) } else { Note("This device isn't connected any more.") }
        }
    }

    @ViewBuilder
    private func content(_ d: AudioDevice) -> some View {
        let id = d.id
        HStack(spacing: 12) {
            DeviceIcon(symbol: Self.symbol(d), active: true, size: 40)
            VStack(alignment: .leading, spacing: 2) {
                Text(d.name).tfont(13, .semibold).lineLimit(2)
                Text([model.isDemo ? nil : ProAudio.manufacturer(id), d.transportLabel].compactMap { $0 }.joined(separator: " · "))
                    .tfont(11).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16).padding(.vertical, 6)

        // Sample rate
        let rates = model.isDemo ? [44_100, 48_000, 96_000] : AudioSystem.availableSampleRates(id)
        let rate = model.isDemo ? 48_000 : AudioSystem.sampleRate(id)
        SectionTitle(text: "Sample Rate")
        if rates.count > 1 {
            ChoiceChips(options: rates.suffix(5).map { ($0, OutputPage.kHz($0)) }, selected: rate) { r in
                AudioSystem.setSampleRate(id, r); model.proChanged()
            }
        } else {
            Note(OutputPage.kHz(rate))
        }

        // Format
        let formats = model.isDemo ? (choices: [ProAudio.Format(channels: 2, bits: 16, float: false), ProAudio.Format(channels: 2, bits: 24, float: false)],
                                      current: Optional(ProAudio.Format(channels: 2, bits: 24, float: false))) : ProAudio.formats(id, input: input)
        if !formats.choices.isEmpty {
            SectionTitle(text: "Format")
            if formats.choices.count > 1 {
                ChoiceChips(options: formats.choices.suffix(4).map { ($0, $0.label) }, selected: formats.current ?? formats.choices[0]) { f in
                    ProAudio.setFormat(id, input: input, f); model.proChanged()
                }
            }
            if let f = formats.current { Note(f.detail) }
        }

        // Source
        let sources = model.isDemo ? (choices: [ProAudio.Choice](), current: UInt32?.none, settable: false) : ProAudio.sources(id, input: input)
        if sources.choices.count > 1 {
            SectionTitle(text: input ? "Input Source" : "Output Source")
            if sources.settable {
                ChoiceChips(options: sources.choices.prefix(4).map { ($0.id, $0.name) }, selected: sources.current ?? sources.choices[0].id) { s in
                    ProAudio.setSource(id, input: input, s); model.proChanged()
                }
            } else if let c = sources.current, let name = sources.choices.first(where: { $0.id == c })?.name {
                Note(name)
            }
        }

        // Clock
        let clocks = model.isDemo ? (choices: [ProAudio.Choice](), current: UInt32?.none, settable: false) : ProAudio.clocks(id)
        if clocks.choices.count > 1 && clocks.settable {
            SectionTitle(text: "Clock Source")
            ChoiceChips(options: clocks.choices.prefix(4).map { ($0.id, $0.name) }, selected: clocks.current ?? clocks.choices[0].id) { c in
                ProAudio.setClock(id, c); model.proChanged()
            }
        }

        // Channels
        let channels = model.isDemo ? [(channel: 1, volume: 0.7, settable: true, muted: Optional(false)), (channel: 2, volume: 0.7, settable: true, muted: Optional(false))]
                                    : ProAudio.channelVolumes(id, input: input)
        if channels.count > 1 && channels.contains(where: { $0.settable }) {
            PanelDivider().padding(.top, 4)
            SectionTitle(text: "Channels")
            ForEach(channels, id: \.channel) { ch in
                HStack(spacing: 8) {
                    Text(Self.channelName(ch.channel, of: channels.count)).tfont(11.5).frame(width: 56, alignment: .leading)
                    PanelSlider(value: ch.muted == true ? 0 : ch.volume, onChange: { v in
                        ProAudio.setChannelVolume(id, input: input, channel: ch.channel, v); model.proChanged()
                    }, leading: "", trailing: "", compact: true)
                    .disabled(!ch.settable)
                    Text("\(Int((ch.volume * 100).rounded()))%").tfont(10.5, mono: true).foregroundStyle(.secondary).frame(width: 34, alignment: .trailing)
                }
                .padding(.horizontal, 16).padding(.vertical, 2)
            }
        }

        // Left and right
        if !input, let pair = model.isDemo ? (left: 1, right: 2, settable: true) : ProAudio.stereoPair(id), pair.settable, d.outputChannels >= 2 {
            PanelDivider().padding(.top, 4)
            SectionTitle(text: "Stereo")
            if d.outputChannels == 2 {
                SettingSwitch(title: "Swap left and right", subtitle: "For speakers set up the wrong way round, or headphones worn backwards",
                              isOn: pair.left > pair.right) { swap in
                    ProAudio.setStereoPair(id, left: swap ? 2 : 1, right: swap ? 1 : 2); model.proChanged()
                }
            } else {
                let pairs = stride(from: 1, to: d.outputChannels, by: 2).prefix(4).map { ($0, "\($0)–\($0 + 1)") }
                ChoiceChips(options: pairs, selected: min(pair.left, pair.right)) { first in
                    ProAudio.setStereoPair(id, left: first, right: first + 1); model.proChanged()
                }
                Note("Which channels play stereo sound, for speakers wired to other outputs of a multichannel interface.")
            }
        }

        // Timing and alerts
        PanelDivider().padding(.top, 4)
        SectionTitle(text: "Timing")
        VStack(alignment: .leading, spacing: 3) {
            if let ms = model.isDemo ? 11.3 : ProAudio.latency(id, input: input) {
                infoRow(input ? "Input latency" : "Output latency", String(format: "%.1f ms", ms))
            }
            if !model.isDemo, ProAudio.actualSampleRate(id) > 0 {
                infoRow("Running at", String(format: "%.2f Hz", ProAudio.actualSampleRate(id)))
            }
            infoRow("Buffer", "\(model.isDemo ? 512 : ProAudio.bufferFrames(id)) frames")
        }
        .padding(.horizontal, 16).padding(.vertical, 4)
        if d.isBluetooth {
            Note("Bluetooth adds more delay than the device reports, often 150 to 250 ms, so sound can trail video slightly.")
        }
        if !input && !model.isDemo && ProAudio.canPlayAlerts(id) {
            SettingSwitch(title: "Play alerts and sound effects here", isOn: AudioSystem.systemOutputDevice() == id) { on in
                if on { ProAudio.setAlertDevice(id) } else if let o = model.output, o.id != id { ProAudio.setAlertDevice(o.id) }
                model.proChanged()
            }
        }

        // Combined devices
        if d.isAggregate && !d.isMultiOutput {
            PanelDivider().padding(.top, 4)
            SectionTitle(text: "Combines")
            let members = model.isDemo ? [] : ProAudio.members(id)
            let clock = model.isDemo ? nil : ProAudio.clockMember(id)
            ForEach(members, id: \.self) { u in
                HStack {
                    Text(model.device(u)?.name ?? "Not connected").tfont(12.5)
                    Spacer()
                    if u == clock { Text("Clock").tfont(11).foregroundStyle(.secondary) }
                }
                .padding(.horizontal, 16).padding(.vertical, 2)
            }
            if CombinedMics.isTimbreMade(d) {
                HoverRow(action: { CombinedMics.remove(d); model.proChanged(); model.page = .pro }) {
                    Text("Remove This Combined Device").tfont(13).foregroundStyle(.red)
                }
            }
        }
    }

    private func infoRow(_ k: String, _ v: String) -> some View {
        HStack {
            Text(k).tfont(12)
            Spacer()
            Text(v).tfont(12, mono: true).foregroundStyle(.secondary)
        }
    }

    static func channelName(_ ch: Int, of count: Int) -> String {
        if count == 2 { return ch == 1 ? "Left" : "Right" }
        return "Channel \(ch)"
    }

    static func symbol(_ d: AudioDevice) -> String {
        if d.isAggregate && !d.isMultiOutput { return d.hasOutput ? "hifispeaker.2" : "mic.badge.plus" }
        return d.hasOutput ? d.symbol : (d.kind == .builtInMic ? "mic" : (d.isBluetooth ? d.symbol : "mic"))
    }

    /// "48 kHz · 24-bit · 2 ch · 12 ms" for the device list.
    static func summary(_ d: AudioDevice, input: Bool, demo: Bool) -> String {
        if demo { return "48 kHz · 24-bit · \(input ? d.inputChannels : d.outputChannels) ch" }
        var parts = [OutputPage.kHz(AudioSystem.sampleRate(d.id))]
        if let f = ProAudio.formats(d.id, input: input).current { parts.append(f.float ? "\(f.bits)-bit float" : "\(f.bits)-bit") }
        parts.append("\(input ? d.inputChannels : d.outputChannels) ch")
        if let ms = ProAudio.latency(d.id, input: input) { parts.append(String(format: "%.0f ms", ms)) }
        return parts.joined(separator: " · ")
    }
}

final class CombineState: ObservableObject {
    @Published var picked: [String] = []
    @Published var message: String?
}

/// Sound Pro › Combine Microphones: makes one input out of several, for recording apps.
struct CombinePage: View {
    @ObservedObject var model: Model
    @StateObject private var state = CombineState()

    var body: some View {
        let mics = model.inputs.filter { !$0.isAggregate }
        let made = model.inputs.filter(CombinedMics.isTimbreMade)
        VStack(alignment: .leading, spacing: 0) {
            DetailHeader(title: "Combine Microphones") { model.page = .pro }
            Text("Tick two or more. Timbre makes one input that has them all, kept in time with each other. Recording apps (GarageBand, Logic, OBS, Audacity) get each microphone on its own channels, to record them as separate tracks.")
                .tfont(11).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 16).padding(.vertical, 4)
            ForEach(mics) { d in
                CheckRow(title: d.name, subtitle: "\(d.inputChannels) ch · \(d.transportLabel)", checked: state.picked.contains(d.uid)) {
                    if let i = state.picked.firstIndex(of: d.uid) { state.picked.remove(at: i) } else { state.picked.append(d.uid) }
                }
            }
            HStack {
                Button("Combine \(state.picked.count < 2 ? "" : "\(state.picked.count) ")Microphones") { combine(mics) }
                    .buttonStyle(PillButtonStyle())
                    .disabled(state.picked.count < 2)
                Spacer()
            }
            .padding(.horizontal, 16).padding(.vertical, 8)
            if let m = state.message { Note(m) }
            Note("Call apps like Zoom and FaceTime use only the first two channels, so there you'd hear the first microphone. Mixing several into one voice needs an audio driver, which Timbre doesn't install.")
            if !made.isEmpty {
                PanelDivider().padding(.top, 4)
                SectionTitle(text: "Made by Timbre")
                ForEach(made) { d in
                    HeaderRow(title: d.name, subtitle: "\(d.inputChannels) channels") { model.page = .proDevice(d.uid, input: true) }
                }
            }
        }
    }

    private func combine(_ mics: [AudioDevice]) {
        let names = state.picked.compactMap { u in mics.first { $0.uid == u }?.name }
        guard !model.isDemo else { return }
        if CombinedMics.create(name: CombinedMics.suggestedName(names), members: state.picked) != nil {
            state.message = "Made “\(CombinedMics.suggestedName(names))”. Pick it as the input in any app, or here."
            state.picked = []
        } else {
            state.message = "macOS didn't make the combined device. Check the microphones are still connected."
        }
        model.proChanged()
    }
}
