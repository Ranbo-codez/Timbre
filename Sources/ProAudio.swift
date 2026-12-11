import CoreAudio
import Foundation

/// The settings Audio MIDI Setup changes, read and written through Core Audio's public properties.
enum ProAudio {
    private static func scope(_ input: Bool) -> AudioObjectPropertyScope {
        input ? kAudioObjectPropertyScopeInput : kAudioObjectPropertyScopeOutput
    }

    static func manufacturer(_ id: AudioObjectID) -> String? {
        CA.string(id, CA.address(kAudioObjectPropertyManufacturer)).flatMap { $0.isEmpty ? nil : $0 }
    }

    static func actualSampleRate(_ id: AudioObjectID) -> Double {
        CA.value(id, CA.address(kAudioDevicePropertyActualSampleRate), default: Float64(0))
    }

    // MARK: Formats (bit depth)

    /// A sample format a device can run at: channels, bits, integer or floating point.
    struct Format: Hashable {
        let channels: Int
        let bits: Int
        let float: Bool
        var label: String { float ? "\(bits)-bit float" : "\(bits)-bit" }
        var detail: String { "\(channels) ch · " + (float ? "\(bits)-bit floating point" : "\(bits)-bit integer") }
    }

    static func streams(_ id: AudioObjectID, input: Bool) -> [AudioObjectID] {
        CA.array(id, CA.address(kAudioDevicePropertyStreams, scope(input)), of: AudioObjectID.self)
    }

    private static func format(_ d: AudioStreamBasicDescription) -> Format? {
        guard d.mFormatID == kAudioFormatLinearPCM, d.mBitsPerChannel > 0 else { return nil }
        return Format(channels: Int(d.mChannelsPerFrame), bits: Int(d.mBitsPerChannel), float: d.mFormatFlags & kAudioFormatFlagIsFloat != 0)
    }

    /// The formats the first stream offers at the current sample rate, and the one in use.
    static func formats(_ id: AudioObjectID, input: Bool) -> (choices: [Format], current: Format?) {
        guard let stream = streams(id, input: input).first else { return ([], nil) }
        let rate = AudioSystem.sampleRate(id)
        let all = CA.array(stream, CA.address(kAudioStreamPropertyAvailablePhysicalFormats), of: AudioStreamRangedDescription.self)
        var choices: [Format] = []
        for r in all where rate <= 0 || (r.mSampleRateRange.mMinimum <= rate + 1 && r.mSampleRateRange.mMaximum >= rate - 1) {
            if let f = format(r.mFormat), !choices.contains(f) { choices.append(f) }
        }
        let current = format(CA.value(stream, CA.address(kAudioStreamPropertyPhysicalFormat), default: AudioStreamBasicDescription()))
        return (choices.sorted { ($0.channels, $0.bits, $0.float ? 1 : 0) < ($1.channels, $1.bits, $1.float ? 1 : 0) }, current)
    }

    @discardableResult
    static func setFormat(_ id: AudioObjectID, input: Bool, _ f: Format) -> Bool {
        guard let stream = streams(id, input: input).first else { return false }
        let rate = AudioSystem.sampleRate(id)
        let all = CA.array(stream, CA.address(kAudioStreamPropertyAvailablePhysicalFormats), of: AudioStreamRangedDescription.self)
        guard var match = all.first(where: { format($0.mFormat) == f && $0.mSampleRateRange.mMinimum <= rate + 1 && $0.mSampleRateRange.mMaximum >= rate - 1 })?.mFormat
        else { return false }
        match.mSampleRate = rate
        return CA.setValue(stream, CA.address(kAudioStreamPropertyPhysicalFormat), match)
    }

    // MARK: Sources and clocks

    /// A named choice a device offers: its input or output source (Internal Microphone, Line In …) or its clock.
    struct Choice: Hashable, Identifiable {
        let id: UInt32
        let name: String
    }

    private static func name(_ device: AudioObjectID, _ selector: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope, _ value: UInt32) -> String? {
        var v = value
        var name: Unmanaged<CFString>?
        var translation = withUnsafeMutablePointer(to: &v) { vp in
            withUnsafeMutablePointer(to: &name) { np in
                AudioValueTranslation(mInputData: vp, mInputDataSize: UInt32(MemoryLayout<UInt32>.size),
                                      mOutputData: np, mOutputDataSize: UInt32(MemoryLayout<Unmanaged<CFString>?>.size))
            }
        }
        var a = CA.address(selector, scope)
        var size = UInt32(MemoryLayout<AudioValueTranslation>.size)
        guard AudioObjectHasProperty(device, &a), AudioObjectGetPropertyData(device, &a, 0, nil, &size, &translation) == noErr,
              let n = name?.takeRetainedValue() as String?, !n.isEmpty else { return nil }
        return n
    }

    static func sources(_ id: AudioObjectID, input: Bool) -> (choices: [Choice], current: UInt32?, settable: Bool) {
        let s = scope(input)
        let ids = CA.array(id, CA.address(kAudioDevicePropertyDataSources, s), of: UInt32.self)
        let choices = ids.map { Choice(id: $0, name: name(id, kAudioDevicePropertyDataSourceNameForIDCFString, s, $0) ?? "Source \($0)") }
        let a = CA.address(kAudioDevicePropertyDataSource, s)
        return (choices, CA.has(id, a) ? CA.value(id, a, default: UInt32(0)) : nil, CA.settable(id, a))
    }

    @discardableResult
    static func setSource(_ id: AudioObjectID, input: Bool, _ source: UInt32) -> Bool {
        CA.setValue(id, CA.address(kAudioDevicePropertyDataSource, scope(input)), source)
    }

    static func clocks(_ id: AudioObjectID) -> (choices: [Choice], current: UInt32?, settable: Bool) {
        let ids = CA.array(id, CA.address(kAudioDevicePropertyClockSources), of: UInt32.self)
        let choices = ids.map { Choice(id: $0, name: name(id, kAudioDevicePropertyClockSourceNameForIDCFString, kAudioObjectPropertyScopeGlobal, $0) ?? "Clock \($0)") }
        let a = CA.address(kAudioDevicePropertyClockSource)
        return (choices, CA.has(id, a) ? CA.value(id, a, default: UInt32(0)) : nil, CA.settable(id, a))
    }

    @discardableResult
    static func setClock(_ id: AudioObjectID, _ clock: UInt32) -> Bool {
        CA.setValue(id, CA.address(kAudioDevicePropertyClockSource), clock)
    }

    // MARK: Channels

    /// Channels with a volume of their own (1-based), as Audio MIDI Setup lists them.
    static func channelVolumes(_ id: AudioObjectID, input: Bool) -> [(channel: Int, volume: Double, settable: Bool, muted: Bool?)] {
        let s = scope(input)
        let count = CA.channelCount(id, scope: s)
        guard count > 0 else { return [] }
        return (1...min(count, 32)).compactMap { ch in
            let a = CA.address(kAudioDevicePropertyVolumeScalar, s, UInt32(ch))
            guard CA.has(id, a) else { return nil }
            let m = CA.address(kAudioDevicePropertyMute, s, UInt32(ch))
            return (ch, Double(CA.value(id, a, default: Float32(0))), CA.settable(id, a),
                    CA.has(id, m) ? CA.value(id, m, default: UInt32(0)) != 0 : nil)
        }
    }

    @discardableResult
    static func setChannelVolume(_ id: AudioObjectID, input: Bool, channel: Int, _ v: Double) -> Bool {
        CA.setValue(id, CA.address(kAudioDevicePropertyVolumeScalar, scope(input), UInt32(channel)), Float32(min(max(v, 0), 1)))
    }

    @discardableResult
    static func setChannelMuted(_ id: AudioObjectID, input: Bool, channel: Int, _ m: Bool) -> Bool {
        CA.setValue(id, CA.address(kAudioDevicePropertyMute, scope(input), UInt32(channel)), UInt32(m ? 1 : 0))
    }

    /// Which two channels play left and right (1-based), and whether it can be changed.
    static func stereoPair(_ id: AudioObjectID) -> (left: Int, right: Int, settable: Bool)? {
        let a = CA.address(kAudioDevicePropertyPreferredChannelsForStereo, kAudioObjectPropertyScopeOutput)
        guard CA.has(id, a) else { return nil }
        let pair = CA.value(id, a, default: (UInt32(1), UInt32(2)))
        return (Int(pair.0), Int(pair.1), CA.settable(id, a))
    }

    @discardableResult
    static func setStereoPair(_ id: AudioObjectID, left: Int, right: Int) -> Bool {
        CA.setValue(id, CA.address(kAudioDevicePropertyPreferredChannelsForStereo, kAudioObjectPropertyScopeOutput), (UInt32(left), UInt32(right)))
    }

    // MARK: Timing

    /// The delay from an app to the speaker (or from the microphone to an app), in milliseconds.
    static func latency(_ id: AudioObjectID, input: Bool) -> Double? {
        let rate = AudioSystem.sampleRate(id)
        guard rate > 0, CA.channelCount(id, scope: scope(input)) > 0 else { return nil }
        let s = scope(input)
        let device = CA.value(id, CA.address(kAudioDevicePropertyLatency, s), default: UInt32(0))
        let safety = CA.value(id, CA.address(kAudioDevicePropertySafetyOffset, s), default: UInt32(0))
        let buffer = CA.value(id, CA.address(kAudioDevicePropertyBufferFrameSize), default: UInt32(0))
        let stream = streams(id, input: input).first.map { CA.value($0, CA.address(kAudioStreamPropertyLatency), default: UInt32(0)) } ?? 0
        return Double(device + safety + buffer + stream) / rate * 1000
    }

    static func bufferFrames(_ id: AudioObjectID) -> Int {
        Int(CA.value(id, CA.address(kAudioDevicePropertyBufferFrameSize), default: UInt32(0)))
    }

    // MARK: Alerts

    static func canPlayAlerts(_ id: AudioObjectID) -> Bool {
        CA.value(id, CA.address(kAudioDevicePropertyDeviceCanBeDefaultSystemDevice, kAudioObjectPropertyScopeOutput), default: UInt32(0)) != 0
    }

    @discardableResult
    static func setAlertDevice(_ id: AudioObjectID) -> Bool {
        CA.setValue(CA.system, CA.address(kAudioHardwarePropertyDefaultSystemOutputDevice), id)
    }

    // MARK: Combined devices

    /// The devices inside an aggregate (several outputs, or combined microphones), in order.
    static func members(_ id: AudioObjectID) -> [String] {
        CA.strings(id, CA.address(kAudioAggregateDevicePropertyFullSubDeviceList))
    }

    static func clockMember(_ id: AudioObjectID) -> String? {
        CA.string(id, CA.address(kAudioAggregateDevicePropertyClockDevice)).flatMap { $0.isEmpty ? nil : $0 }
    }
}

/// Several microphones as one device: the same kind of aggregate Audio MIDI Setup makes. Recording apps
/// (GarageBand, Logic, OBS, Audacity) see each microphone on its own channels; call apps use the first one's.
enum CombinedMics {
    static let uidPrefix = "com.ranbirdhall.timbre.mics."

    static func isTimbreMade(_ d: AudioDevice) -> Bool { d.uid.hasPrefix(uidPrefix) }

    /// Makes the combined device and returns it. The clock comes from a built-in or wired microphone when there
    /// is one, and the others follow it with drift correction, so they stay in time.
    @discardableResult
    static func create(name: String, members uids: [String]) -> AudioObjectID? {
        let devices = AudioSystem.devices()
        let present = uids.filter { u in devices.contains { $0.uid == u && $0.hasInput } }
        guard present.count >= 2 else { return nil }
        let clock = present.first { u in devices.first { $0.uid == u }.map { !$0.isBluetooth } ?? false } ?? present[0]
        let ordered = [clock] + present.filter { $0 != clock }
        let sub: [[String: Any]] = ordered.map { [kAudioSubDeviceUIDKey: $0, kAudioSubDeviceDriftCompensationKey: $0 == clock ? 0 : 1] }
        let description: [String: Any] = [
            kAudioAggregateDeviceNameKey: name,
            kAudioAggregateDeviceUIDKey: uidPrefix + UUID().uuidString,
            kAudioAggregateDeviceMainSubDeviceKey: clock,
            kAudioAggregateDeviceClockDeviceKey: clock,
            kAudioAggregateDeviceIsStackedKey: 0,
            kAudioAggregateDeviceIsPrivateKey: 0,
            kAudioAggregateDeviceSubDeviceListKey: sub,
        ]
        var id = AudioObjectID(kAudioObjectUnknown)
        guard AudioHardwareCreateAggregateDevice(description as CFDictionary, &id) == noErr, id != kAudioObjectUnknown else { return nil }
        return id
    }

    /// Removes a combined device Timbre made (never one made elsewhere).
    @discardableResult
    static func remove(_ d: AudioDevice) -> Bool {
        guard isTimbreMade(d) else { return false }
        return AudioHardwareDestroyAggregateDevice(d.id) == noErr
    }

    /// A name from the members: "MacBook Pro Microphone + USB Mic", or "3 Microphones".
    static func suggestedName(_ names: [String]) -> String {
        names.count == 2 ? "\(names[0]) + \(names[1])" : "\(names.count) Microphones"
    }
}
