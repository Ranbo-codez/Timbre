import Foundation

/// Coefficients of one second-order filter section (RBJ "Audio EQ Cookbook" forms), normalised so a0 = 1.
struct Biquad: Equatable {
    var b0 = 1.0, b1 = 0.0, b2 = 0.0, a1 = 0.0, a2 = 0.0

    static let passThrough = Biquad()

    static func peaking(_ f: Double, q: Double, gainDB: Double, rate: Double) -> Biquad {
        guard abs(gainDB) > 0.01 else { return .passThrough }
        let a = pow(10, gainDB / 40), w = 2 * .pi * min(f, rate * 0.49) / rate
        let alpha = sin(w) / (2 * q), c = cos(w)
        return Biquad(a0: 1 + alpha / a, b0: 1 + alpha * a, b1: -2 * c, b2: 1 - alpha * a, a1: -2 * c, a2: 1 - alpha / a)
    }

    static func lowShelf(_ f: Double, gainDB: Double, rate: Double, slope: Double = 1) -> Biquad {
        guard abs(gainDB) > 0.01 else { return .passThrough }
        let a = pow(10, gainDB / 40), w = 2 * .pi * min(f, rate * 0.49) / rate, c = cos(w)
        let alpha = sin(w) / 2 * sqrt((a + 1 / a) * (1 / slope - 1) + 2), s = 2 * sqrt(a) * alpha
        return Biquad(a0: (a + 1) + (a - 1) * c + s, b0: a * ((a + 1) - (a - 1) * c + s), b1: 2 * a * ((a - 1) - (a + 1) * c),
                      b2: a * ((a + 1) - (a - 1) * c - s), a1: -2 * ((a - 1) + (a + 1) * c), a2: (a + 1) + (a - 1) * c - s)
    }

    static func highShelf(_ f: Double, gainDB: Double, rate: Double, slope: Double = 1) -> Biquad {
        guard abs(gainDB) > 0.01 else { return .passThrough }
        let a = pow(10, gainDB / 40), w = 2 * .pi * min(f, rate * 0.49) / rate, c = cos(w)
        let alpha = sin(w) / 2 * sqrt((a + 1 / a) * (1 / slope - 1) + 2), s = 2 * sqrt(a) * alpha
        return Biquad(a0: (a + 1) - (a - 1) * c + s, b0: a * ((a + 1) + (a - 1) * c + s), b1: -2 * a * ((a - 1) + (a + 1) * c),
                      b2: a * ((a + 1) + (a - 1) * c - s), a1: 2 * ((a - 1) - (a + 1) * c), a2: (a + 1) - (a - 1) * c - s)
    }

    static func lowPass(_ f: Double, q: Double = 0.7071, rate: Double) -> Biquad {
        let w = 2 * .pi * min(f, rate * 0.49) / rate, alpha = sin(w) / (2 * q), c = cos(w)
        return Biquad(a0: 1 + alpha, b0: (1 - c) / 2, b1: 1 - c, b2: (1 - c) / 2, a1: -2 * c, a2: 1 - alpha)
    }

    static func highPass(_ f: Double, q: Double = 0.7071, rate: Double) -> Biquad {
        let w = 2 * .pi * min(f, rate * 0.49) / rate, alpha = sin(w) / (2 * q), c = cos(w)
        return Biquad(a0: 1 + alpha, b0: (1 + c) / 2, b1: -(1 + c), b2: (1 + c) / 2, a1: -2 * c, a2: 1 - alpha)
    }

    private init(a0: Double, b0: Double, b1: Double, b2: Double, a1: Double, a2: Double) {
        self.b0 = b0 / a0; self.b1 = b1 / a0; self.b2 = b2 / a0; self.a1 = a1 / a0; self.a2 = a2 / a0
    }

    init() {}

    /// Gain in dB at frequency `f`, for drawing the curve and for the self-test.
    func response(at f: Double, rate: Double) -> Double {
        let w = 2 * Double.pi * f / rate
        let (c1, s1, c2, s2) = (cos(w), sin(w), cos(2 * w), sin(2 * w))
        let nr = b0 + b1 * c1 + b2 * c2, ni = -(b1 * s1 + b2 * s2)
        let dr = 1 + a1 * c1 + a2 * c2, di = -(a1 * s1 + a2 * s2)
        let mag = sqrt((nr * nr + ni * ni) / max(dr * dr + di * di, 1e-30))
        return 20 * log10(max(mag, 1e-12))
    }
}

/// The equalizer's ten bands (ISO octave centres) and its presets.
enum EQ {
    static let frequencies: [Double] = [32, 64, 125, 250, 500, 1000, 2000, 4000, 8000, 16000]
    static let labels = ["32", "64", "125", "250", "500", "1K", "2K", "4K", "8K", "16K"]
    static let range = -12.0...12.0
    static let q = 1.41   // one octave wide

    /// Shelves at the two ends, bells in between, as on a hardware graphic EQ.
    static func sections(_ gains: [Double], rate: Double) -> [Biquad] {
        frequencies.indices.map { i in
            let g = i < gains.count ? gains[i] : 0
            if i == 0 { return Biquad.lowShelf(frequencies[i] * 1.5, gainDB: g, rate: rate) }
            if i == frequencies.count - 1 { return Biquad.highShelf(frequencies[i] / 1.5, gainDB: g, rate: rate) }
            return Biquad.peaking(frequencies[i], q: q, gainDB: g, rate: rate)
        }
    }

    /// The response of a set of sections, in dB, for the curve on the Equalizer page.
    static func curve(_ sections: [Biquad], rate: Double = 48_000, points: Int = 96) -> [(f: Double, db: Double)] {
        (0..<points).map { i in
            let f = 20 * pow(1000, Double(i) / Double(points - 1))   // 20 Hz … 20 kHz, log spaced
            return (f, sections.reduce(0) { $0 + $1.response(at: f, rate: rate) })
        }
    }

    struct Preset: Identifiable, Equatable {
        let name: String
        let gains: [Double]
        var id: String { name }
    }

    static let presets: [Preset] = [
        .init(name: "Flat", gains: [0, 0, 0, 0, 0, 0, 0, 0, 0, 0]),
        .init(name: "Bass Boost", gains: [6, 5, 4, 2, 0, 0, 0, 0, 0, 0]),
        .init(name: "Bass Reducer", gains: [-6, -5, -4, -2, 0, 0, 0, 0, 0, 0]),
        .init(name: "Treble Boost", gains: [0, 0, 0, 0, 0, 1, 2, 4, 5, 6]),
        .init(name: "Vocal", gains: [-2, -2, -1, 0, 2, 3, 3, 2, 0, -1]),
        .init(name: "Podcast", gains: [-4, -3, -1, 0, 1, 3, 4, 3, 1, -1]),
        .init(name: "Loudness", gains: [5, 4, 1, 0, -1, 0, 0, 1, 3, 4]),
        .init(name: "Acoustic", gains: [3, 3, 2, 1, 1, 1, 2, 3, 2, 1]),
        .init(name: "Electronic", gains: [4, 4, 1, 0, -2, 1, 0, 1, 3, 4]),
        .init(name: "Hip-Hop", gains: [5, 4, 2, 3, -1, -1, 1, 0, 2, 3]),
        .init(name: "Jazz", gains: [3, 2, 1, 2, -1, -1, 0, 1, 2, 3]),
        .init(name: "Classical", gains: [4, 3, 2, 1, -1, -1, 0, 2, 3, 3]),
        .init(name: "Rock", gains: [4, 3, 2, 0, -1, -1, 1, 2, 3, 4]),
        .init(name: "Pop", gains: [-1, 0, 2, 3, 4, 3, 1, 0, -1, -1]),
        .init(name: "Late Night", gains: [-3, -2, 0, 1, 2, 2, 1, 0, -1, -2]),
    ]

    /// The preset these gains match, if any.
    static func preset(matching gains: [Double]) -> Preset? {
        presets.first { p in p.gains.count == gains.count && zip(p.gains, gains).allSatisfy { abs($0 - $1) < 0.05 } }
    }
}

/// One filter section's running state for one channel (transposed direct form II).
struct BiquadState {
    var z1 = 0.0, z2 = 0.0

    @inline(__always)
    mutating func process(_ x: Double, _ c: Biquad) -> Double {
        let y = c.b0 * x + z1
        z1 = c.b1 * x - c.a1 * y + z2
        z2 = c.b2 * x - c.a2 * y
        return y
    }
}

/// A peak limiter that keeps the output under `ceiling` without clipping: instant attack, smooth release.
struct Limiter {
    var ceiling: Float = 0.966   // −0.3 dBFS
    private var gain: Float = 1
    private var releaseCoefficient: Float = 0

    mutating func prepare(rate: Double, release: Double = 0.08) {
        releaseCoefficient = Float(exp(-1 / (release * rate)))
        gain = 1
    }

    /// Limits a stereo frame in place; returns the gain used (for the meter).
    @inline(__always)
    mutating func process(_ l: inout Float, _ r: inout Float) {
        let peak = max(abs(l), abs(r))
        let target: Float = peak * gain > ceiling ? ceiling / max(peak, 1e-9) : 1
        gain = target < gain ? target : target + (gain - target) * releaseCoefficient
        l *= gain; r *= gain
        // A last safety net against anything the envelope can't catch in time.
        if abs(l) > 1 { l = l > 0 ? 1 : -1 }
        if abs(r) > 1 { r = r > 0 ? 1 : -1 }
    }
}

/// A gentle, programme-dependent compressor for Night Mode: quiet parts come up, loud parts come down.
struct Compressor {
    var thresholdDB: Float = -24
    var ratio: Float = 3
    var makeupDB: Float = 6
    private var envelope: Float = 0
    private var attack: Float = 0
    private var release: Float = 0

    mutating func prepare(rate: Double) {
        attack = Float(exp(-1 / (0.010 * rate)))
        release = Float(exp(-1 / (0.250 * rate)))
        envelope = 0
    }

    @inline(__always)
    mutating func process(_ l: inout Float, _ r: inout Float) {
        let level = max(abs(l), abs(r))
        envelope = level > envelope ? level + (envelope - level) * attack : level + (envelope - level) * release
        let db = 20 * log10f(max(envelope, 1e-6))
        let over = db - thresholdDB
        let reduction = over > 0 ? over - over / ratio : 0
        let g = powf(10, (makeupDB - reduction) / 20)
        l *= g; r *= g
    }
}

/// Headphone crossfeed: a little of each side, low-passed and delayed, mixed into the other, as speakers
/// in a room do. Makes hard-panned stereo less tiring on headphones.
struct Crossfeed {
    private var lowL = BiquadState(), lowR = BiquadState()
    private var coefficient = Biquad.passThrough
    private var delayL = [Float](repeating: 0, count: 64), delayR = [Float](repeating: 0, count: 64)
    private var index = 0
    private var delay = 1
    private let amount: Float = 0.30

    mutating func prepare(rate: Double) {
        coefficient = .lowPass(700, q: 0.5, rate: rate)
        delay = max(1, min(63, Int((0.0003 * rate).rounded())))   // about 0.3 ms, the gap between the ears
        lowL = BiquadState(); lowR = BiquadState()
        delayL = [Float](repeating: 0, count: 64); delayR = [Float](repeating: 0, count: 64)
        index = 0
    }

    @inline(__always)
    mutating func process(_ l: inout Float, _ r: inout Float) {
        let fl = Float(lowL.process(Double(l), coefficient)), fr = Float(lowR.process(Double(r), coefficient))
        delayL[index] = fl; delayR[index] = fr
        let read = (index - delay + 64) & 63
        let toR = delayL[read], toL = delayR[read]
        index = (index + 1) & 63
        let norm: Float = 1 / (1 + amount)
        let nl = (l + toL * amount) * norm, nr = (r + toR * amount) * norm
        l = nl; r = nr
    }
}

extension Double {
    var dBToGain: Double { pow(10, self / 20) }
}
