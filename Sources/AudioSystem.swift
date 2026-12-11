import AudioToolbox
import CoreAudio
import Foundation

/// Small helpers over the Core Audio property API.
enum CA {
    static let system = AudioObjectID(kAudioObjectSystemObject)

    static func address(_ selector: AudioObjectPropertySelector,
                        _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal,
                        _ element: AudioObjectPropertyElement = kAudioObjectPropertyElementMain) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: element)
    }

    static func has(_ id: AudioObjectID, _ address: AudioObjectPropertyAddress) -> Bool {
        var a = address
        return AudioObjectHasProperty(id, &a)
    }

    static func settable(_ id: AudioObjectID, _ address: AudioObjectPropertyAddress) -> Bool {
        var a = address
        var out: DarwinBoolean = false
        guard AudioObjectHasProperty(id, &a), AudioObjectIsPropertySettable(id, &a, &out) == noErr else { return false }
        return out.boolValue
    }

    static func value<T>(_ id: AudioObjectID, _ address: AudioObjectPropertyAddress, default fallback: T) -> T {
        var a = address
        var v = fallback
        var size = UInt32(MemoryLayout<T>.size)
        guard AudioObjectHasProperty(id, &a), AudioObjectGetPropertyData(id, &a, 0, nil, &size, &v) == noErr else { return fallback }
        return v
    }

    @discardableResult
    static func setValue<T>(_ id: AudioObjectID, _ address: AudioObjectPropertyAddress, _ value: T) -> Bool {
        var a = address
        var v = value
        return AudioObjectSetPropertyData(id, &a, 0, nil, UInt32(MemoryLayout<T>.size), &v) == noErr
    }

    static func string(_ id: AudioObjectID, _ address: AudioObjectPropertyAddress) -> String? {
        var a = address
        guard AudioObjectHasProperty(id, &a) else { return nil }
        var size = UInt32(MemoryLayout<CFString?>.size)
        var s: Unmanaged<CFString>?
        guard AudioObjectGetPropertyData(id, &a, 0, nil, &size, &s) == noErr, let s else { return nil }
        return s.takeRetainedValue() as String
    }

    static func array<T>(_ id: AudioObjectID, _ address: AudioObjectPropertyAddress, of: T.Type) -> [T] {
        var a = address
        var size: UInt32 = 0
        guard AudioObjectHasProperty(id, &a), AudioObjectGetPropertyDataSize(id, &a, 0, nil, &size) == noErr, size > 0 else { return [] }
        let count = Int(size) / MemoryLayout<T>.stride
        let buffer = UnsafeMutablePointer<T>.allocate(capacity: count)
        defer { buffer.deallocate() }
        guard AudioObjectGetPropertyData(id, &a, 0, nil, &size, buffer) == noErr else { return [] }
        return Array(UnsafeBufferPointer(start: buffer, count: Int(size) / MemoryLayout<T>.stride))
    }

    /// A property that holds one CFArray of strings (an aggregate's sub-device list). It's a single value, not an
    /// array of values, so it can't be read with `array(_:_:of:)`.
    static func strings(_ id: AudioObjectID, _ address: AudioObjectPropertyAddress) -> [String] {
        var a = address
        guard AudioObjectHasProperty(id, &a) else { return [] }
        var size = UInt32(MemoryLayout<CFArray?>.size)
        var list: Unmanaged<CFArray>?
        guard AudioObjectGetPropertyData(id, &a, 0, nil, &size, &list) == noErr, let list else { return [] }
        return (list.takeRetainedValue() as NSArray).compactMap { $0 as? String }
    }

    /// Channel counts of each stream buffer of a device in one direction.
    static func bufferLayout(_ id: AudioObjectID, scope: AudioObjectPropertyScope) -> [Int] {
        var a = address(kAudioDevicePropertyStreamConfiguration, scope)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(id, &a, 0, nil, &size) == noErr, size > 0 else { return [] }
        let raw = UnsafeMutableRawPointer.allocate(byteCount: Int(size), alignment: 16)
        defer { raw.deallocate() }
        guard AudioObjectGetPropertyData(id, &a, 0, nil, &size, raw) == noErr else { return [] }
        let list = UnsafeMutableAudioBufferListPointer(raw.assumingMemoryBound(to: AudioBufferList.self))
        return list.map { Int($0.mNumberChannels) }
    }

    static func channelCount(_ id: AudioObjectID, scope: AudioObjectPropertyScope) -> Int {
        bufferLayout(id, scope: scope).reduce(0, +)
    }

    /// Core Audio's objects for every running copy of Timbre (normally just this one). They're kept out of every
    /// tap: two copies tapping each other's sound would feed back.
    static func timbreProcessObjects() -> [AudioObjectID] {
        let mine = Bundle.main.bundleIdentifier ?? "com.ranbirdhall.timbre"
        var list = array(system, address(kAudioHardwarePropertyProcessObjectList), of: AudioObjectID.self).filter {
            string($0, address(kAudioProcessPropertyBundleID)) == mine
        }
        if let own = processObject(pid: getpid()), !list.contains(own) { list.append(own) }
        return list
    }

    /// The Core Audio object for a running process, used to keep Timbre's own sound out of its tap.
    static func processObject(pid: pid_t) -> AudioObjectID? {
        var a = address(kAudioHardwarePropertyTranslatePIDToProcessObject)
        var p = pid
        var object = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &a, UInt32(MemoryLayout<pid_t>.size), &p, &size, &object) == noErr,
              object != kAudioObjectUnknown else { return nil }
        return object
    }
}

/// An audio device as the panel shows it.
struct AudioDevice: Identifiable, Equatable, Hashable {
    let id: AudioObjectID
    let uid: String
    let name: String
    let transport: UInt32
    let outputChannels: Int
    let inputChannels: Int
    let isAggregate: Bool
    /// What the device is, by what macOS reports (headphones jack, AirPods, a display's speakers …).
    var kind: Kind

    enum Kind: String { case builtInSpeakers, builtInMic, headphones, airPods, airPodsPro, airPodsMax, beats, bluetooth, usb, display, airPlay, virtual, multiOutput, other }

    var hasOutput: Bool { outputChannels > 0 }
    var hasInput: Bool { inputChannels > 0 }
    var isBluetooth: Bool { transport == kAudioDeviceTransportTypeBluetooth || transport == kAudioDeviceTransportTypeBluetoothLE }
    var isMultiOutput: Bool { uid == MultiOutput.uid }
    var isHeadphones: Bool { [.headphones, .airPods, .airPodsPro, .airPodsMax, .beats].contains(kind) }

    /// The Bluetooth address in a Bluetooth device's UID ("AA-BB-CC-DD-EE-FF:output"), lower-cased.
    var bluetoothAddress: String? {
        guard isBluetooth else { return nil }
        let head = uid.split(separator: ":").first.map(String.init) ?? uid
        let hex = head.replacingOccurrences(of: "-", with: "").lowercased()
        return hex.count == 12 && hex.allSatisfy(\.isHexDigit) ? hex : nil
    }

    var symbol: String {
        // A microphone on its own (USB, iPhone, a Bluetooth mic) looks like a microphone, not a speaker.
        if hasInput && !hasOutput {
            switch kind {
            case .other, .usb, .bluetooth, .virtual:
                if transport == kAudioDeviceTransportTypeContinuityCaptureWireless || transport == kAudioDeviceTransportTypeContinuityCaptureWired { return "iphone" }
                return "mic"
            default: break
            }
        }
        switch kind {
        case .builtInSpeakers: return "laptopcomputer"
        case .builtInMic: return "mic"
        case .headphones: return "headphones"
        case .airPods: return "airpods"
        case .airPodsPro: return "airpodspro"
        case .airPodsMax: return "airpodsmax"
        case .beats: return "beats.headphones"
        case .bluetooth: return "hifispeaker"
        case .usb: return "cable.connector"
        case .display: return "display"
        case .airPlay: return "airplayaudio"
        case .virtual: return "waveform"
        case .multiOutput: return "hifispeaker.2"
        case .other: return "speaker.wave.2"
        }
    }

    var transportLabel: String {
        switch transport {
        case kAudioDeviceTransportTypeBuiltIn: return "Built-in"
        case kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE: return "Bluetooth"
        case kAudioDeviceTransportTypeUSB: return "USB"
        case kAudioDeviceTransportTypeHDMI: return "HDMI"
        case kAudioDeviceTransportTypeDisplayPort: return "DisplayPort"
        case kAudioDeviceTransportTypeAirPlay: return "AirPlay"
        case kAudioDeviceTransportTypeThunderbolt: return "Thunderbolt"
        case kAudioDeviceTransportTypeAggregate: return isMultiOutput ? "Several outputs" : "Aggregate"
        case kAudioDeviceTransportTypeVirtual: return "Virtual"
        case kAudioDeviceTransportTypeContinuityCaptureWired, kAudioDeviceTransportTypeContinuityCaptureWireless: return "Continuity"
        default: return "Audio device"
        }
    }
}

/// The Mac's audio devices, the defaults, and volume. All calls are cheap property reads and writes.
enum AudioSystem {
    static func allDeviceIDs() -> [AudioObjectID] {
        CA.array(CA.system, CA.address(kAudioHardwarePropertyDevices), of: AudioObjectID.self)
    }

    static func device(_ id: AudioObjectID) -> AudioDevice? {
        guard let uid = CA.string(id, CA.address(kAudioDevicePropertyDeviceUID)) else { return nil }
        // Devices macOS hides (and the helper aggregates other apps make for voice processing) stay hidden here too.
        if CA.value(id, CA.address(kAudioDevicePropertyIsHidden), default: UInt32(0)) != 0 { return nil }
        if uid.hasPrefix("CADefaultDeviceAggregate") || uid.hasPrefix(Engine.aggregateUIDPrefix) { return nil }
        let name = CA.string(id, CA.address(kAudioObjectPropertyName)) ?? "Audio Device"
        let transport = CA.value(id, CA.address(kAudioDevicePropertyTransportType), default: UInt32(0))
        let out = CA.channelCount(id, scope: kAudioObjectPropertyScopeOutput)
        let input = CA.channelCount(id, scope: kAudioObjectPropertyScopeInput)
        let isAggregate = transport == kAudioDeviceTransportTypeAggregate
        var d = AudioDevice(id: id, uid: uid, name: name, transport: transport, outputChannels: out,
                            inputChannels: input, isAggregate: isAggregate, kind: .other)
        d.kind = kind(of: d)
        return d
    }

    static func devices() -> [AudioDevice] { allDeviceIDs().compactMap(device) }

    private static func kind(of d: AudioDevice) -> AudioDevice.Kind {
        if d.isMultiOutput { return .multiOutput }
        let lower = d.name.lowercased()
        switch d.transport {
        case kAudioDeviceTransportTypeBuiltIn:
            if !d.hasOutput { return .builtInMic }
            // Apple silicon Macs list the headphone jack as its own device ("External Headphones").
            if lower.contains("headphone") { return .headphones }
            // The headphone jack shows up as its own data source of the built-in output.
            let source = CA.value(d.id, CA.address(kAudioDevicePropertyDataSource, kAudioObjectPropertyScopeOutput), default: UInt32(0))
            return source == 0x6864706E /* 'hdpn' */ ? .headphones : .builtInSpeakers
        case kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE:
            if lower.contains("airpods max") { return .airPodsMax }
            if lower.contains("airpods pro") { return .airPodsPro }
            if lower.contains("airpods") { return .airPods }
            if lower.contains("beats") || lower.contains("powerbeats") { return .beats }
            if let model = Headphones.shared.model(forAudioUID: d.uid) { return model.kind }
            return lower.contains("speaker") ? .bluetooth : .headphones
        case kAudioDeviceTransportTypeHDMI, kAudioDeviceTransportTypeDisplayPort: return .display
        case kAudioDeviceTransportTypeAirPlay: return .airPlay
        case kAudioDeviceTransportTypeVirtual: return .virtual
        case kAudioDeviceTransportTypeUSB:
            return lower.contains("headset") || lower.contains("headphone") ? .headphones : .usb
        default: return .other
        }
    }

    // MARK: Defaults

    static func defaultDevice(input: Bool) -> AudioObjectID {
        CA.value(CA.system, CA.address(input ? kAudioHardwarePropertyDefaultInputDevice : kAudioHardwarePropertyDefaultOutputDevice),
                 default: AudioObjectID(kAudioObjectUnknown))
    }

    static func systemOutputDevice() -> AudioObjectID {
        CA.value(CA.system, CA.address(kAudioHardwarePropertyDefaultSystemOutputDevice), default: AudioObjectID(kAudioObjectUnknown))
    }

    /// Makes `id` the output. Alert sounds follow it when they were following the old output (macOS's
    /// "Play sound effects through: Selected sound output device").
    @discardableResult
    static func setDefaultOutput(_ id: AudioObjectID) -> Bool {
        let old = defaultDevice(input: false)
        let alertsFollowed = systemOutputDevice() == old
        let ok = CA.setValue(CA.system, CA.address(kAudioHardwarePropertyDefaultOutputDevice), id)
        if ok, alertsFollowed, CA.value(id, CA.address(kAudioDevicePropertyDeviceCanBeDefaultSystemDevice, kAudioObjectPropertyScopeOutput), default: UInt32(1)) != 0 {
            CA.setValue(CA.system, CA.address(kAudioHardwarePropertyDefaultSystemOutputDevice), id)
        }
        return ok
    }

    @discardableResult
    static func setDefaultInput(_ id: AudioObjectID) -> Bool {
        CA.setValue(CA.system, CA.address(kAudioHardwarePropertyDefaultInputDevice), id)
    }

    // MARK: Volume

    private static func scope(_ input: Bool) -> AudioObjectPropertyScope {
        input ? kAudioObjectPropertyScopeInput : kAudioObjectPropertyScopeOutput
    }

    /// The device's own volume control: its main one, or its first channels' (as macOS's own slider does).
    private static func volumeAddresses(_ id: AudioObjectID, input: Bool) -> [AudioObjectPropertyAddress] {
        let main = CA.address(kAudioDevicePropertyVolumeScalar, scope(input), kAudioObjectPropertyElementMain)
        if CA.has(id, main) { return [main] }
        let channels = max(1, min(CA.channelCount(id, scope: scope(input)), 2))
        return (1...channels).map { CA.address(kAudioDevicePropertyVolumeScalar, scope(input), UInt32($0)) }.filter { CA.has(id, $0) }
    }

    /// Whether macOS can set this device's volume (HDMI and DisplayPort speakers, and multi-output devices, often can't).
    static func hasVolume(_ id: AudioObjectID, input: Bool = false) -> Bool {
        volumeAddresses(id, input: input).contains { CA.settable(id, $0) }
    }

    static func volume(_ id: AudioObjectID, input: Bool = false) -> Double? {
        let addresses = volumeAddresses(id, input: input)
        guard !addresses.isEmpty else { return nil }
        let values = addresses.map { Double(CA.value(id, $0, default: Float32(0))) }
        return values.max()
    }

    @discardableResult
    static func setVolume(_ id: AudioObjectID, _ value: Double, input: Bool = false) -> Bool {
        let v = Float32(min(max(value, 0), 1))
        var ok = false
        for a in volumeAddresses(id, input: input) where CA.settable(id, a) { ok = CA.setValue(id, a, v) || ok }
        return ok
    }

    private static func muteAddress(_ id: AudioObjectID, input: Bool) -> AudioObjectPropertyAddress? {
        let main = CA.address(kAudioDevicePropertyMute, scope(input), kAudioObjectPropertyElementMain)
        if CA.has(id, main) { return main }
        let first = CA.address(kAudioDevicePropertyMute, scope(input), 1)
        return CA.has(id, first) ? first : nil
    }

    static func isMuted(_ id: AudioObjectID, input: Bool = false) -> Bool? {
        muteAddress(id, input: input).map { CA.value(id, $0, default: UInt32(0)) != 0 }
    }

    static func canMute(_ id: AudioObjectID, input: Bool = false) -> Bool {
        muteAddress(id, input: input).map { CA.settable(id, $0) } ?? false
    }

    @discardableResult
    static func setMuted(_ id: AudioObjectID, _ muted: Bool, input: Bool = false) -> Bool {
        guard let a = muteAddress(id, input: input), CA.settable(id, a) else { return false }
        var ok = CA.setValue(id, a, UInt32(muted ? 1 : 0))
        // Some devices mute per channel only.
        if a.mElement == 1, CA.has(id, CA.address(kAudioDevicePropertyMute, scope(input), 2)) {
            ok = CA.setValue(id, CA.address(kAudioDevicePropertyMute, scope(input), 2), UInt32(muted ? 1 : 0)) && ok
        }
        return ok
    }

    // MARK: Format

    static func sampleRate(_ id: AudioObjectID) -> Double {
        CA.value(id, CA.address(kAudioDevicePropertyNominalSampleRate), default: Float64(0))
    }

    static func availableSampleRates(_ id: AudioObjectID) -> [Double] {
        let ranges = CA.array(id, CA.address(kAudioDevicePropertyAvailableNominalSampleRates), of: AudioValueRange.self)
        let common: [Double] = [44_100, 48_000, 88_200, 96_000, 176_400, 192_000, 352_800, 384_000]
        var rates = Set<Double>()
        for r in ranges {
            if r.mMinimum == r.mMaximum { rates.insert(r.mMinimum) }
            else { common.filter { $0 >= r.mMinimum && $0 <= r.mMaximum }.forEach { rates.insert($0) } }
        }
        return rates.sorted()
    }

    @discardableResult
    static func setSampleRate(_ id: AudioObjectID, _ rate: Double) -> Bool {
        CA.setValue(id, CA.address(kAudioDevicePropertyNominalSampleRate), Float64(rate))
    }

    /// Bits per sample of the device's first output (or input) stream's physical format, if it says.
    static func bitDepth(_ id: AudioObjectID, input: Bool = false) -> Int? {
        let streams = CA.array(id, CA.address(kAudioDevicePropertyStreams, scope(input)), of: AudioObjectID.self)
        guard let s = streams.first else { return nil }
        let f = CA.value(s, CA.address(kAudioStreamPropertyPhysicalFormat), default: AudioStreamBasicDescription())
        return f.mBitsPerChannel > 0 ? Int(f.mBitsPerChannel) : nil
    }

    static func latencyMilliseconds(_ id: AudioObjectID) -> Double? {
        let rate = sampleRate(id)
        guard rate > 0 else { return nil }
        let device = CA.value(id, CA.address(kAudioDevicePropertyLatency, kAudioObjectPropertyScopeOutput), default: UInt32(0))
        let safety = CA.value(id, CA.address(kAudioDevicePropertySafetyOffset, kAudioObjectPropertyScopeOutput), default: UInt32(0))
        let buffer = CA.value(id, CA.address(kAudioDevicePropertyBufferFrameSize), default: UInt32(0))
        return Double(device + safety + buffer) / rate * 1000
    }

    // MARK: Watching

    /// Calls `handler` on the main queue whenever devices come or go or a default changes.
    static func watch(_ handler: @escaping () -> Void) {
        for selector in [kAudioHardwarePropertyDevices, kAudioHardwarePropertyDefaultOutputDevice,
                         kAudioHardwarePropertyDefaultInputDevice, kAudioHardwarePropertyDefaultSystemOutputDevice] {
            var a = CA.address(selector)
            AudioObjectAddPropertyListenerBlock(CA.system, &a, DispatchQueue.main) { _, _ in handler() }
        }
    }
}
