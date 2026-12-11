import AudioToolbox
import CoreAudio
import Foundation
import os

/// Timbre's sound engine. A Core Audio tap takes what's playing to your output, Timbre processes it, and plays
/// the result to the same output (or several). There's no driver to install and nothing to restart.
///
/// Nothing is recorded, saved or sent anywhere: the sound passes through a few small buffers in memory for
/// the milliseconds it takes to process. When nothing in Settings changes the sound, the engine isn't running
/// at all, and your audio goes straight from apps to the output as if Timbre weren't there.
final class Engine {
    static let shared = Engine()
    static let aggregateUIDPrefix = "com.ranbirdhall.timbre.engine"

    enum State: Equatable {
        case off, running, failed(String)
        var isRunning: Bool { self == .running }
    }

    struct Request: Equatable {
        var sound: SoundSettings
        /// The output apps play to (the default output), then any others that should play the same sound.
        var outputs: [AudioDevice]
        /// Gain for an output that has no volume of its own (HDMI and DisplayPort speakers, several outputs).
        var softwareVolume: Double = 1
        var softwareMuted = false
        /// Apps with a volume of their own. Each gets its own tap; everything else shares one.
        var apps: [AppStream] = []

        var needsEngine: Bool { !outputs.isEmpty && (sound.isActive || softwareVolume < 0.999 || softwareMuted || !apps.isEmpty) }
    }

    /// An app's processes and the volume it plays at.
    struct AppStream: Equatable {
        var key: String
        var objects: [AudioObjectID]
        var volume: Double
        var muted: Bool
        var gain: Float { muted ? 0 : Float(Processor.loudnessCurve(volume)) }
    }

    static let maxApps = Processor.maxTaps - 1

    private(set) var state: State = .off { didSet { if state != oldValue { onChange?() } } }
    var onChange: (() -> Void)?
    let processor = Processor()

    private var tapIDs: [AudioObjectID] = []
    private var aggregateID = AudioObjectID(kAudioObjectUnknown)
    private var procID: AudioDeviceIOProcID?
    private var built: (outputs: [String], spatial: String, rate: Double, apps: [String])?
    /// The apps that got a tap of their own in the running engine, in tap order (after the shared one).
    private(set) var tappedApps: [String] = []
    private var request: Request?
    /// The audio-capture permission was refused: don't keep asking on every change.
    private(set) var permissionDenied = false
    private(set) var sampleRate = 48_000.0

    /// Starts, changes or stops the engine to match `request`.
    func apply(_ r: Request) {
        request = r
        guard r.needsEngine else { stop(); return }
        let spatialKey = Self.spatialKey(r)
        let rate = AudioSystem.sampleRate(r.outputs[0].id)
        let outputs = r.outputs.map(\.uid)
        if state.isRunning, let b = built, b.outputs == outputs, b.spatial == spatialKey, abs(b.rate - rate) < 1, b.apps == Self.appsKey(r) {
            processor.stage(r, rate: sampleRate, tapOrder: tappedApps)
            return
        }
        start(r, spatialKey: spatialKey)
    }

    /// Tries again after a failure (say, after audio-capture permission is granted).
    func retry() {
        permissionDenied = false
        built = nil
        if let r = request { apply(r) }
    }

    private static func appsKey(_ r: Request) -> [String] {
        r.apps.prefix(maxApps).map { "\($0.key):\($0.objects.map(String.init).joined(separator: ","))" }
    }

    private static func spatialKey(_ r: Request) -> String {
        guard r.sound.spatial != .off else { return "off" }
        return "\(r.sound.spatial.rawValue)-\(r.sound.room.rawValue)-\(outputType(for: r.outputs[0]))"
    }

    static func outputType(for d: AudioDevice) -> UInt32 {
        if d.isHeadphones { return 1 }                       // kSpatialMixerOutputType_Headphones
        if d.kind == .builtInSpeakers { return 2 }           // kSpatialMixerOutputType_BuiltInSpeakers
        return 3                                             // kSpatialMixerOutputType_ExternalSpeakers
    }

    // MARK: Start and stop

    private func start(_ r: Request, spatialKey: String) {
        stop()
        guard !permissionDenied else { state = .failed("Timbre needs permission to process your Mac's sound."); return }
        let main = r.outputs[0]
        let members = r.outputs.filter { !$0.isMultiOutput }
        let outputs = members.isEmpty ? MultiOutput.members().compactMap { u in AudioSystem.devices().first { $0.uid == u } } : members
        guard !outputs.isEmpty else { state = .failed("No output to play to."); return }

        // 1. The taps: everything apps play to the output, muted at the output while Timbre plays it instead. Apps
        //    with a volume of their own each get their own tap, and are left out of the shared one.
        let own = CA.timbreProcessObjects()
        let apps = Array(r.apps.prefix(Self.maxApps))
        let excluded = own + apps.flatMap(\.objects)
        let description: CATapDescription
        if main.isMultiOutput {
            description = CATapDescription(stereoGlobalTapButExcludeProcesses: excluded)
        } else {
            description = CATapDescription(excludingProcesses: excluded, deviceUID: main.uid, stream: 0)
        }
        description.name = "Timbre"
        description.isPrivate = true
        description.muteBehavior = .mutedWhenTapped
        var tap = AudioObjectID(kAudioObjectUnknown)
        let tapStatus = AudioHardwareCreateProcessTap(description, &tap)
        guard tapStatus == noErr, tap != kAudioObjectUnknown else {
            permissionDenied = tapStatus == OSStatus(bitPattern: 0x6E6F7065) /* 'nope' */ || tapStatus == -1
            state = .failed(permissionDenied ? "Timbre needs permission to process your Mac's sound." : "Couldn't take the sound (\(tapStatus)).")
            return
        }
        tapIDs = [tap]
        var tapList: [[String: Any]] = [[kAudioSubTapUIDKey: description.uuid.uuidString, kAudioSubTapDriftCompensationKey: 1]]
        tappedApps = []
        for app in apps {
            let d = main.isMultiOutput ? CATapDescription(stereoMixdownOfProcesses: app.objects)
                                       : CATapDescription(processes: app.objects, deviceUID: main.uid, stream: 0)
            d.name = "Timbre: \(app.key)"
            d.isPrivate = true
            d.muteBehavior = .mutedWhenTapped
            var t = AudioObjectID(kAudioObjectUnknown)
            // An app that quit a moment ago can't be tapped: leave it out rather than fail everything.
            guard AudioHardwareCreateProcessTap(d, &t) == noErr, t != kAudioObjectUnknown else { continue }
            tapIDs.append(t)
            tappedApps.append(app.key)
            tapList.append([kAudioSubTapUIDKey: d.uuid.uuidString, kAudioSubTapDriftCompensationKey: 1])
        }

        // 2. A private aggregate: the output(s) plus the tap, so one callback reads the tap and writes the outputs.
        let clock = outputs[0].uid
        let sub: [[String: Any]] = outputs.map { [kAudioSubDeviceUIDKey: $0.uid, kAudioSubDeviceDriftCompensationKey: $0.uid == clock ? 0 : 1] }
        let aggregateDescription: [String: Any] = [
            kAudioAggregateDeviceNameKey: "Timbre",
            kAudioAggregateDeviceUIDKey: "\(Self.aggregateUIDPrefix).\(UUID().uuidString)",
            kAudioAggregateDeviceMainSubDeviceKey: clock,
            kAudioAggregateDeviceIsPrivateKey: 1,
            kAudioAggregateDeviceIsStackedKey: 0,
            kAudioAggregateDeviceSubDeviceListKey: sub,
            kAudioAggregateDeviceTapListKey: tapList,
            // The engine sleeps while nothing plays, so headphones aren't kept streaming silence.
            kAudioAggregateDeviceTapAutoStartKey: 1,
        ]
        var aggregate = AudioObjectID(kAudioObjectUnknown)
        guard AudioHardwareCreateAggregateDevice(aggregateDescription as CFDictionary, &aggregate) == noErr, aggregate != kAudioObjectUnknown else {
            stop(); state = .failed("Couldn't set up the sound engine."); return
        }
        aggregateID = aggregate
        sampleRate = AudioSystem.sampleRate(aggregate)
        if sampleRate <= 0 { sampleRate = AudioSystem.sampleRate(main.id) }

        // 3. Where things are in the callback's buffer lists.
        guard let routing = Routing(aggregate: aggregate, outputs: outputs, taps: tapIDs) else {
            stop(); state = .failed("The output's format isn't supported."); return
        }

        // 4. The processing chain, including Apple's spatial renderer when it's on.
        processor.prepare(rate: sampleRate, maxFrames: Int(CA.value(aggregate, CA.address(kAudioDevicePropertyBufferFrameSize), default: UInt32(512))))
        if r.sound.spatial != .off {
            processor.spatial = SpatialRenderer(rate: sampleRate, mode: r.sound.spatial, room: r.sound.room, outputType: Self.outputType(for: outputs[0]))
        }
        processor.stage(r, rate: sampleRate, tapOrder: tappedApps)

        let p = processor
        var proc: AudioDeviceIOProcID?
        let status = AudioDeviceCreateIOProcIDWithBlock(&proc, aggregate, nil) { _, input, _, output, _ in
            routing.run(input: input, output: output, processor: p)
        }
        guard status == noErr, let proc else { stop(); state = .failed("Couldn't start the sound engine (\(status))."); return }
        procID = proc
        guard AudioDeviceStart(aggregate, proc) == noErr else { stop(); state = .failed("Couldn't start the sound engine."); return }
        built = (r.outputs.map(\.uid), spatialKey, AudioSystem.sampleRate(main.id), Self.appsKey(r))
        state = .running
    }

    func stop() {
        if aggregateID != kAudioObjectUnknown {
            if let procID {
                AudioDeviceStop(aggregateID, procID)
                AudioDeviceDestroyIOProcID(aggregateID, procID)
            }
            AudioHardwareDestroyAggregateDevice(aggregateID)
        }
        procID = nil
        aggregateID = AudioObjectID(kAudioObjectUnknown)
        for t in tapIDs { AudioHardwareDestroyProcessTap(t) }
        tapIDs = []
        tappedApps = []
        processor.spatial = nil
        built = nil
        if case .failed = state { return }
        state = .off
    }

    /// Extra delay the engine adds, in milliseconds (one buffer, plus the spatial renderer's own).
    var addedLatency: Double? {
        guard state.isRunning, sampleRate > 0 else { return nil }
        let frames = CA.value(aggregateID, CA.address(kAudioDevicePropertyBufferFrameSize), default: UInt32(512))
        return Double(frames) / sampleRate * 1000 + (processor.spatial?.latencySeconds ?? 0) * 1000
    }
}

/// Which buffers in the aggregate's callback hold the tap, and which belong to each output.
private final class Routing {
    struct Slot { let buffer: Int; let channel: Int; let stride: Int }
    let taps: [[Slot]]              // per tap (the shared one first, then each app's): up to two channels
    let outputs: [[Slot]]           // per output: its first two channels
    let outputBufferCount: Int

    init?(aggregate: AudioObjectID, outputs: [AudioDevice], taps tapIDs: [AudioObjectID]) {
        // Inputs: each member's own input streams come first (a USB headset's microphone, say), then the taps in order.
        var index = 0
        for d in outputs { index += CA.bufferLayout(d.id, scope: kAudioObjectPropertyScopeInput).count }
        let inputs = CA.bufferLayout(aggregate, scope: kAudioObjectPropertyScopeInput)
        if index >= inputs.count { index = max(0, inputs.count - tapIDs.count) }
        guard index < inputs.count, !tapIDs.isEmpty else { return nil }
        // How many buffers each tap brings: one if interleaved, else one per channel (equal shares if unknown).
        let remaining = inputs.count - index
        var perTap = tapIDs.map { t -> Int in
            let f = CA.value(t, CA.address(kAudioTapPropertyFormat), default: AudioStreamBasicDescription())
            guard f.mChannelsPerFrame > 0 else { return 0 }
            return f.mFormatFlags & kAudioFormatFlagIsNonInterleaved != 0 ? Int(f.mChannelsPerFrame) : 1
        }
        if perTap.contains(0) || perTap.reduce(0, +) != remaining { perTap = Array(repeating: max(1, remaining / tapIDs.count), count: tapIDs.count) }
        var slots: [[Slot]] = []
        var at = index
        for n in perTap {
            let s = at < inputs.count ? Routing.firstTwo(layout: inputs, from: at, limit: min(inputs.count, at + n)) : []
            slots.append(s)
            at += n
        }
        taps = slots

        let outs = CA.bufferLayout(aggregate, scope: kAudioObjectPropertyScopeOutput)
        outputBufferCount = outs.count
        var start = 0
        var perOutput: [[Slot]] = []
        for d in outputs {
            let n = CA.bufferLayout(d.id, scope: kAudioObjectPropertyScopeOutput).count
            if n > 0, start < outs.count { perOutput.append(Routing.firstTwo(layout: outs, from: start, limit: min(outs.count, start + n))) }
            start += n
        }
        self.outputs = perOutput
        guard !(taps.first ?? []).isEmpty, !perOutput.isEmpty else { return nil }
    }

    private static func firstTwo(layout: [Int], from: Int, limit: Int) -> [Slot] {
        var slots: [Slot] = []
        var b = from
        while slots.count < 2, b < limit {
            let n = layout[b]
            for c in 0..<n where slots.count < 2 { slots.append(Slot(buffer: b, channel: c, stride: n)) }
            b += 1
        }
        return slots
    }

    /// The real-time callback: no allocation, no locks that wait, no Objective-C.
    @inline(__always)
    func run(input: UnsafePointer<AudioBufferList>, output: UnsafeMutablePointer<AudioBufferList>, processor p: Processor) {
        let ins = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input))
        let outs = UnsafeMutableAudioBufferListPointer(output)
        // Silence everything first: channels Timbre doesn't write stay quiet.
        for b in outs { if let d = b.mData { memset(d, 0, Int(b.mDataByteSize)) } }
        guard let first = outputs.first?.first, first.buffer < outs.count else { return }
        let frames = min(Int(outs[first.buffer].mDataByteSize) / (4 * max(first.stride, 1)), p.capacity)
        guard frames > 0 else { return }

        // Mix the taps, each at its own volume (silence from any that isn't delivering yet).
        let l = p.left, r = p.right
        memset(l, 0, frames * 4); memset(r, 0, frames * 4)
        p.beginCycle()
        for (k, tap) in taps.enumerated() where !tap.isEmpty {
            guard tap[0].buffer < ins.count, let src = ins[tap[0].buffer].mData?.assumingMemoryBound(to: Float.self),
                  Int(ins[tap[0].buffer].mDataByteSize) >= frames * 4 * tap[0].stride else { continue }
            let s0 = tap[0], s1 = tap.count > 1 ? tap[1] : tap[0]
            let src1 = s1.buffer < ins.count ? ins[s1.buffer].mData?.assumingMemoryBound(to: Float.self) ?? src : src
            let (from, to) = p.tapGainRamp(k)
            let step = (to - from) / Float(frames)
            var g = from
            var peak: Float = 0
            for i in 0..<frames {
                let a = src[i * s0.stride + s0.channel], b = src1[i * s1.stride + s1.channel]
                peak = max(peak, abs(a), abs(b))
                l[i] += a * g
                r[i] += b * g
                g += step
            }
            p.noteTapPeak(k, peak, gain: max(from, to))
        }

        p.process(frames: frames)

        for slots in outputs {
            if slots.count == 1 {
                let s = slots[0]
                guard s.buffer < outs.count, let dst = outs[s.buffer].mData?.assumingMemoryBound(to: Float.self) else { continue }
                for i in 0..<frames { dst[i * s.stride + s.channel] = (l[i] + r[i]) * 0.5 }
            } else {
                let a = slots[0], b = slots[1]
                guard a.buffer < outs.count, b.buffer < outs.count,
                      let da = outs[a.buffer].mData?.assumingMemoryBound(to: Float.self),
                      let db = outs[b.buffer].mData?.assumingMemoryBound(to: Float.self) else { continue }
                for i in 0..<frames {
                    da[i * a.stride + a.channel] = l[i]
                    db[i * b.stride + b.channel] = r[i]
                }
            }
        }
    }
}

/// The processing chain. Settings are handed to the audio thread through a lock it only ever *tries*: if the
/// main thread holds it at that instant, the audio thread keeps the previous settings for one more buffer.
final class Processor {
    struct Params {
        var sectionCount = 0
        var preGain: Float = 1
        var gainL: Float = 1
        var gainR: Float = 1
        var mono = false
        var crossfeed = false
        var night = false
        var spatial = false
        var outputGain: Float = 1
    }

    static let maxSections = 24
    static let maxTaps = 33
    private(set) var capacity = 0
    /// Each tap's volume (the shared tap is always at 1), staged by the main thread and ramped per buffer.
    private let stagedTapGains = UnsafeMutablePointer<Float>.allocate(capacity: maxTaps)
    private let liveTapGains = UnsafeMutablePointer<Float>.allocate(capacity: maxTaps)
    private let tapGainNow = UnsafeMutablePointer<Float>.allocate(capacity: maxTaps)
    /// The loudest recent sample from each tap, before its volume (for the level meters).
    let tapPeaks = UnsafeMutablePointer<Float>.allocate(capacity: maxTaps)
    /// The same after its volume: what it adds to the mix.
    let tapOutPeaks = UnsafeMutablePointer<Float>.allocate(capacity: maxTaps)
    /// The apps in tap order, as staged (index 0 is the shared tap).
    private(set) var tapOrder: [String] = []
    /// For the self-test and the panel: frames processed so far, and the loudest input sample lately.
    private(set) var framesProcessed = 0
    private(set) var inputPeak: Float = 0
    private(set) var left: UnsafeMutablePointer<Float> = .allocate(capacity: 1)
    private(set) var right: UnsafeMutablePointer<Float> = .allocate(capacity: 1)
    var spatial: SpatialRenderer?

    private let lock: UnsafeMutablePointer<os_unfair_lock> = {
        let p = UnsafeMutablePointer<os_unfair_lock>.allocate(capacity: 1)
        p.initialize(to: os_unfair_lock())
        return p
    }()
    private var staged = Params()
    private let stagedSections = UnsafeMutablePointer<Biquad>.allocate(capacity: maxSections)
    private var stagedVersion = 0

    private var live = Params()
    private let liveSections = UnsafeMutablePointer<Biquad>.allocate(capacity: maxSections)
    private var liveVersion = -1
    private let stateL = UnsafeMutablePointer<BiquadState>.allocate(capacity: maxSections)
    private let stateR = UnsafeMutablePointer<BiquadState>.allocate(capacity: maxSections)
    private var limiter = Limiter()
    private var compressor = Compressor()
    private var crossfeed = Crossfeed()
    private var smoothPre: Float = 1, smoothOut: Float = 1, smoothL: Float = 1, smoothR: Float = 1
    private var smoothing: Float = 0.999

    /// Sizes the buffers and resets every filter. Only while the engine is stopped.
    func prepare(rate: Double, maxFrames: Int) {
        let n = max(4096, maxFrames * 2)
        if n > capacity {
            left.deallocate(); right.deallocate()
            left = .allocate(capacity: n); right = .allocate(capacity: n)
            capacity = n
        }
        for i in 0..<Self.maxSections { stateL[i] = BiquadState(); stateR[i] = BiquadState() }
        for i in 0..<Self.maxTaps { stagedTapGains[i] = 1; liveTapGains[i] = 1; tapGainNow[i] = 1; tapPeaks[i] = 0; tapOutPeaks[i] = 0 }
        limiter.prepare(rate: rate)
        compressor.prepare(rate: rate)
        crossfeed.prepare(rate: rate)
        smoothing = Float(exp(-1 / (0.02 * rate)))   // 20 ms glides for volume and gain changes
        liveVersion = -1
    }

    /// Hands new settings to the audio thread. Main thread.
    func stage(_ r: Engine.Request, rate: Double, tapOrder order: [String] = []) {
        let s = r.sound
        let sections = Array(s.sections(rate: rate).prefix(Self.maxSections))
        var p = Params()
        p.sectionCount = sections.count
        p.preGain = Float(s.headroomDB(rate: rate).dBToGain)
        p.gainL = Float(s.balance > 0 ? 1 - s.balance : 1)
        p.gainR = Float(s.balance < 0 ? 1 + s.balance : 1)
        p.mono = s.mono
        p.crossfeed = s.crossfeed && s.spatial == .off
        p.night = s.nightMode
        p.spatial = s.spatial != .off
        let volume = r.softwareMuted ? 0 : Self.loudnessCurve(r.softwareVolume)
        p.outputGain = Float(volume * s.volumeBoost.dBToGain)
        let gains = order.prefix(Self.maxTaps - 1).map { key in r.apps.first { $0.key == key }?.gain ?? 1 }
        os_unfair_lock_lock(lock)
        staged = p
        tapOrder = order
        stagedTapGains[0] = 1
        for (i, g) in gains.enumerated() { stagedTapGains[i + 1] = g }
        for i in sections.indices { stagedSections[i] = sections[i] }
        stagedVersion += 1
        os_unfair_lock_unlock(lock)
    }

    /// A volume slider position to gain, shaped like macOS's own (roughly 40 dB of range, perceptually even).
    static func loudnessCurve(_ v: Double) -> Double {
        guard v > 0.0005 else { return 0 }
        return pow(10, (v - 1) * 2)   // 1 → 0 dB, 0.5 → −20 dB, 0.1 → −36 dB
    }

    /// Takes newly staged settings, if the main thread isn't holding them right now. Audio thread.
    @inline(__always)
    func beginCycle() {
        if os_unfair_lock_trylock(lock) {
            if stagedVersion != liveVersion {
                let reset = staged.sectionCount != live.sectionCount
                live = staged
                for i in 0..<live.sectionCount { liveSections[i] = stagedSections[i] }
                for i in 0..<Self.maxTaps { liveTapGains[i] = stagedTapGains[i] }
                if reset { for i in 0..<Self.maxSections { stateL[i] = BiquadState(); stateR[i] = BiquadState() } }
                if liveVersion < 0 {
                    smoothPre = live.preGain; smoothOut = live.outputGain; smoothL = live.gainL; smoothR = live.gainR
                    for i in 0..<Self.maxTaps { tapGainNow[i] = liveTapGains[i] }
                }
                liveVersion = stagedVersion
            }
            os_unfair_lock_unlock(lock)
        }
    }

    /// Where tap `k`'s volume starts and ends this buffer (a short glide, so changes don't click). Audio thread.
    @inline(__always)
    func tapGainRamp(_ k: Int) -> (Float, Float) {
        guard k < Self.maxTaps else { return (1, 1) }
        let from = tapGainNow[k], target = liveTapGains[k]
        let to = abs(target - from) < 0.0005 ? target : from + (target - from) * 0.35
        tapGainNow[k] = to
        return (from, to)
    }

    @inline(__always)
    func noteTapPeak(_ k: Int, _ peak: Float, gain: Float) {
        guard k < Self.maxTaps else { return }
        tapPeaks[k] = max(peak, tapPeaks[k] * 0.85)
        tapOutPeaks[k] = max(peak * gain, tapOutPeaks[k] * 0.85)
    }

    /// Processes `frames` of `left`/`right` in place. Audio thread.
    @inline(__always)
    func process(frames: Int) {
        beginCycle()
        let p = live
        let a = smoothing
        let sections = liveSections
        var peak: Float = 0
        for i in 0..<frames { peak = max(peak, abs(left[i]), abs(right[i])) }
        inputPeak = max(peak, inputPeak * 0.9)
        framesProcessed &+= frames
        for i in 0..<frames {
            smoothPre = p.preGain + (smoothPre - p.preGain) * a
            var x = Double(left[i] * smoothPre), y = Double(right[i] * smoothPre)
            for k in 0..<p.sectionCount {
                x = stateL[k].process(x, sections[k])
                y = stateR[k].process(y, sections[k])
            }
            var l = Float(x), r = Float(y)
            if p.mono { let m = (l + r) * 0.5; l = m; r = m }
            smoothL = p.gainL + (smoothL - p.gainL) * a
            smoothR = p.gainR + (smoothR - p.gainR) * a
            l *= smoothL; r *= smoothR
            if p.crossfeed { crossfeed.process(&l, &r) }
            if p.night { compressor.process(&l, &r) }
            left[i] = l; right[i] = r
        }
        if p.spatial, let spatial { spatial.render(left: left, right: right, frames: frames) }
        for i in 0..<frames {
            smoothOut = p.outputGain + (smoothOut - p.outputGain) * a
            var l = left[i] * smoothOut, r = right[i] * smoothOut
            limiter.process(&l, &r)
            left[i] = l; right[i] = r
        }
    }
}
