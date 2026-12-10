import Foundation

/// Spatial Audio: Timbre renders stereo as speakers around you with Apple's own spatial renderer
/// (AUSpatialMixer, the one behind spatial audio on AirPods), for any headphones or speakers.
enum SpatialMode: String, Codable, CaseIterable {
    case off, fixed, headTracked

    var label: String {
        switch self {
        case .off: return "Off"
        case .fixed: return "Fixed"
        case .headTracked: return "Head Tracked"
        }
    }

    var symbol: String {
        switch self {
        case .off: return "person.crop.circle"
        case .fixed: return "person.crop.circle.badge.checkmark"
        case .headTracked: return "dot.radiowaves.left.and.right"
        }
    }

    init(from decoder: Decoder) throws {
        self = SpatialMode(rawValue: (try? decoder.singleValueContainer().decode(String.self)) ?? "") ?? .off
    }
}

/// The room the virtual speakers sit in (the spatial renderer's own reverb).
enum SpatialRoom: String, Codable, CaseIterable {
    case none, small, medium, large

    var label: String {
        switch self {
        case .none: return "Studio"
        case .small: return "Room"
        case .medium: return "Living Room"
        case .large: return "Hall"
        }
    }

    init(from decoder: Decoder) throws {
        self = SpatialRoom(rawValue: (try? decoder.singleValueContainer().decode(String.self)) ?? "") ?? .none
    }
}

/// Everything Timbre does to the sound. With all of it off, Timbre doesn't touch your audio at all.
struct SoundSettings: Codable, Equatable {
    var eqOn = false
    var eqGains = EQ.presets[0].gains
    var spatial = SpatialMode.off
    var room = SpatialRoom.none
    /// Built-in plugins.
    var bassBoost = 0.0          // dB, 0 = off
    var clarity = false
    var nightMode = false
    var crossfeed = false
    var mono = false
    var balance = 0.0            // −1 left … +1 right
    var volumeBoost = 0.0        // dB, 0 = off

    /// True when any of it would change the sound, so the engine needs to run.
    var isActive: Bool {
        (eqOn && eqGains.contains { abs($0) > 0.05 }) || spatial != .off || bassBoost > 0.05 || clarity || nightMode
            || crossfeed || mono || abs(balance) > 0.005 || volumeBoost > 0.05
    }

    /// The linear filters (equalizer, Bass Boost, Clarity) as one cascade.
    func sections(rate: Double) -> [Biquad] {
        var s: [Biquad] = []
        if eqOn { s += EQ.sections(eqGains, rate: rate).filter { $0 != .passThrough } }
        if bassBoost > 0.05 { s.append(.lowShelf(110, gainDB: bassBoost, rate: rate, slope: 0.8)) }
        if clarity {
            s.append(.peaking(250, q: 1.0, gainDB: -2.0, rate: rate))     // less mud
            s.append(.peaking(3200, q: 0.9, gainDB: 3.5, rate: rate))     // more presence
            s.append(.highShelf(9000, gainDB: 1.5, rate: rate))           // a little air
        }
        return s
    }

    /// Headroom so boosts don't push the limiter all the time: half of the largest boost.
    func headroomDB(rate: Double) -> Double {
        let curve = EQ.curve(sections(rate: rate), rate: rate, points: 64)
        let peak = curve.map(\.db).max() ?? 0
        return -max(0, peak) * 0.5
    }

    init() {}
}

extension SoundSettings {
    init(from decoder: Decoder) throws {
        self.init()
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func read<T: Decodable>(_ key: CodingKeys, _ value: inout T) {
            if let v = try? c.decodeIfPresent(T.self, forKey: key) { value = v }
        }
        read(.eqOn, &eqOn); read(.eqGains, &eqGains); read(.spatial, &spatial); read(.room, &room)
        read(.bassBoost, &bassBoost); read(.clarity, &clarity); read(.nightMode, &nightMode)
        read(.crossfeed, &crossfeed); read(.mono, &mono); read(.balance, &balance); read(.volumeBoost, &volumeBoost)
        if eqGains.count != EQ.frequencies.count { eqGains = EQ.presets[0].gains }
        eqGains = eqGains.map { min(max($0, EQ.range.lowerBound), EQ.range.upperBound) }
        bassBoost = min(max(bassBoost, 0), 12)
        volumeBoost = min(max(volumeBoost, 0), 12)
        balance = min(max(balance, -1), 1)
    }
}

/// The plugins Timbre ships with, for the Plugins page.
enum Plugin: String, CaseIterable, Identifiable {
    case equalizer, spatial, bassBoost, clarity, nightMode, crossfeed, volumeBoost, balance, mono

    var id: String { rawValue }

    var name: String {
        switch self {
        case .equalizer: return "Equalizer"
        case .spatial: return "Spatial Audio"
        case .bassBoost: return "Bass Boost"
        case .clarity: return "Vocal Clarity"
        case .nightMode: return "Night Mode"
        case .crossfeed: return "Crossfeed"
        case .volumeBoost: return "Volume Boost"
        case .balance: return "Balance"
        case .mono: return "Mono Audio"
        }
    }

    var symbol: String {
        switch self {
        case .equalizer: return "slider.vertical.3"
        case .spatial: return "person.crop.circle.badge.checkmark"
        case .bassBoost: return "speaker.wave.3.fill"
        case .clarity: return "waveform.and.person.filled"
        case .nightMode: return "moon.fill"
        case .crossfeed: return "arrow.left.arrow.right"
        case .volumeBoost: return "plus.circle.fill"
        case .balance: return "dial.medium"
        case .mono: return "circle.fill"
        }
    }

    var summary: String {
        switch self {
        case .equalizer: return "Ten bands with presets, from 32 Hz to 16 kHz."
        case .spatial: return "Speakers around you, rendered by Apple's spatial audio engine. Beta."
        case .bassBoost: return "A smooth low shelf, without the boom."
        case .clarity: return "Clearer voices for calls, podcasts and films."
        case .nightMode: return "Quiet parts up, loud parts down, so you can listen at a low volume."
        case .crossfeed: return "Mixes a little of each side into the other, like speakers in a room. Easier on headphones."
        case .volumeBoost: return "Up to 12 dB louder than macOS's maximum, with a limiter so it never clips."
        case .balance: return "Move the sound left or right."
        case .mono: return "Both sides play the same sound, for one earbud or one ear."
        }
    }

    func isOn(_ s: SoundSettings) -> Bool {
        switch self {
        case .equalizer: return s.eqOn
        case .spatial: return s.spatial != .off
        case .bassBoost: return s.bassBoost > 0.05
        case .clarity: return s.clarity
        case .nightMode: return s.nightMode
        case .crossfeed: return s.crossfeed
        case .volumeBoost: return s.volumeBoost > 0.05
        case .balance: return abs(s.balance) > 0.005
        case .mono: return s.mono
        }
    }
}
