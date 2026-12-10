import CoreAudio
import Foundation

/// Plays to several outputs at once with a multi-output device: the same kind Audio MIDI Setup makes
/// ("stacked" aggregate), made and removed by Timbre as you tick outputs in the panel.
enum MultiOutput {
    static let uid = "com.ranbirdhall.timbre.multioutput"
    static let name = "Timbre Multi-Output"

    /// The multi-output device, if Timbre has one right now.
    static var deviceID: AudioObjectID? {
        AudioSystem.allDeviceIDs().first { CA.string($0, CA.address(kAudioDevicePropertyDeviceUID)) == uid }
    }

    /// The outputs inside it, in order (the first is the clock everything else follows).
    static func members() -> [String] {
        guard let id = deviceID else { return [] }
        let list = CA.array(id, CA.address(kAudioAggregateDevicePropertyFullSubDeviceList), of: CFString.self)
        if !list.isEmpty { return list.map { $0 as String } }
        return []
    }

    /// Makes (or remakes) the device from `uids` and makes it the output. Fewer than two outputs removes it
    /// and plays to the one left.
    @discardableResult
    static func set(_ uids: [String]) -> AudioObjectID? {
        let devices = AudioSystem.devices()
        let present = uids.filter { u in devices.contains { $0.uid == u && $0.hasOutput && !$0.isMultiOutput } }
        if present.count < 2 {
            let remaining = present.first.flatMap { u in devices.first { $0.uid == u } }
            if let remaining { AudioSystem.setDefaultOutput(remaining.id) }
            remove()
            return remaining?.id
        }
        if members() == present, let id = deviceID {
            AudioSystem.setDefaultOutput(id)
            return id
        }
        remove()
        // The clock comes from a wired or built-in output when there is one: Bluetooth clocks wander the most.
        let clock = present.first { u in devices.first { $0.uid == u }.map { !$0.isBluetooth } ?? false } ?? present[0]
        let ordered = [clock] + present.filter { $0 != clock }
        let sub: [[String: Any]] = ordered.map { u in
            [kAudioSubDeviceUIDKey: u, kAudioSubDeviceDriftCompensationKey: u == clock ? 0 : 1]
        }
        let description: [String: Any] = [
            kAudioAggregateDeviceNameKey: name,
            kAudioAggregateDeviceUIDKey: uid,
            kAudioAggregateDeviceMainSubDeviceKey: clock,
            kAudioAggregateDeviceClockDeviceKey: clock,
            kAudioAggregateDeviceIsStackedKey: 1,
            kAudioAggregateDeviceIsPrivateKey: 0,
            kAudioAggregateDeviceSubDeviceListKey: sub,
        ]
        var id = AudioObjectID(kAudioObjectUnknown)
        guard AudioHardwareCreateAggregateDevice(description as CFDictionary, &id) == noErr, id != kAudioObjectUnknown else { return nil }
        // Core Audio needs a moment before a new aggregate can become the default.
        for _ in 0..<20 {
            if AudioSystem.setDefaultOutput(id) { break }
            usleep(50_000)
        }
        return id
    }

    /// Removes Timbre's multi-output device, first moving the output to its first member if it was playing there.
    static func remove() {
        guard let id = deviceID else { return }
        if AudioSystem.defaultDevice(input: false) == id {
            let first = members().first.flatMap { u in AudioSystem.devices().first { $0.uid == u } }
            if let first { AudioSystem.setDefaultOutput(first.id) }
        }
        AudioHardwareDestroyAggregateDevice(id)
    }
}
