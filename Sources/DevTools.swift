import AppKit
import CoreAudio
import CryptoKit
import SwiftUI

/// Command-line helpers used while developing and testing Timbre.
///   Timbre --selftest              read-only report of every device Timbre can see
///   Timbre --selftest-sound        offline checks of the equalizer, effects, Spatial Audio and settings
///   Timbre --selftest-live         volume and multi-output on this Mac; puts everything back
///   Timbre --selftest-engine       the real engine with a quiet test tone (needs Audio Capture permission)
///   Timbre --selftest-updates [dmg]  release list parsing, signature checks and local installs
///   Timbre --snapshot out.png [page] [--demo]
///   Timbre --icon dir.iconset      renders the app icon
enum DevTools {
    /// Waits while the app keeps working: timers and events only arrive through the app's own event loop.
    static func spin(_ seconds: Double) {
        let app = NSApplication.shared
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            RunLoop.main.run(mode: .default, before: min(end, Date().addingTimeInterval(0.005)))
            while let e = app.nextEvent(matching: .any, until: .distantPast, inMode: .default, dequeue: true) { app.sendEvent(e) }
        }
    }

    // MARK: Report

    static func report() {
        let devices = AudioSystem.devices()
        let out = AudioSystem.defaultDevice(input: false), input = AudioSystem.defaultDevice(input: true)
        print("Timbre \(Version.current) — \(devices.count) audio devices")
        for d in devices {
            var flags: [String] = []
            if d.id == out { flags.append("OUTPUT") }
            if d.id == input { flags.append("INPUT") }
            if d.id == AudioSystem.systemOutputDevice() { flags.append("alerts") }
            let vol = d.hasOutput ? (AudioSystem.volume(d.id).map { String(format: "vol %.0f%%", $0 * 100) } ?? "no volume") : ""
            func pad(_ t: String, _ n: Int) -> String { t.count >= n ? t + " " : t.padding(toLength: n, withPad: " ", startingAt: 0) }
            print("  " + pad(d.name, 34) + pad("\(d.kind)", 16) + "out \(d.outputChannels) in \(d.inputChannels)  "
                  + pad(String(format: "%.0f Hz", AudioSystem.sampleRate(d.id)), 10) + pad(vol, 12) + flags.joined(separator: " "))
        }
        if devices.contains(where: \.isBluetooth) {
            for h in Headphones.shared.refresh() {
                print("  headphones: \(h.model?.name ?? String(format: "product 0x%04X", h.productID)) battery L \(h.batteryLeft.map(String.init) ?? "-") R \(h.batteryRight.map(String.init) ?? "-") case \(h.batteryCase.map(String.init) ?? "-") modes \(h.modes.map(\.label)) now \(h.listeningMode?.label ?? "-")")
            }
        }
        print("  multi-output device: \(MultiOutput.deviceID == nil ? "none" : MultiOutput.members().joined(separator: ", "))")
    }

    // MARK: Offline sound checks

    static func soundTest() {
        var failures = 0
        func check(_ ok: Bool, _ text: String) { print((ok ? "PASS  " : "FAIL  ") + text); if !ok { failures += 1 } }
        let rate = 48_000.0

        // Equalizer
        var bandErrors: [String] = []
        for (i, f) in EQ.frequencies.enumerated() {
            var gains = [Double](repeating: 0, count: 10); gains[i] = 6
            let db = EQ.sections(gains, rate: rate).reduce(0) { $0 + $1.response(at: f, rate: rate) }
            let expected = (i == 0 || i == 9) ? 6.0 * 0.85 : 6.0   // the shelves reach full gain beyond the band centre
            if abs(db - expected) > 1.2 { bandErrors.append("\(EQ.labels[i]): \(String(format: "%.1f", db)) dB") }
        }
        check(bandErrors.isEmpty, "Each band boosts its own frequency by about +6 dB\(bandErrors.isEmpty ? "" : " — " + bandErrors.joined(separator: ", "))")
        check(EQ.sections(EQ.presets[0].gains, rate: rate).allSatisfy { $0 == .passThrough }, "Flat is a true pass-through (no filtering at all)")
        check(EQ.presets.allSatisfy { $0.gains.count == 10 && $0.gains.allSatisfy(EQ.range.contains) }, "All \(EQ.presets.count) presets have ten bands within ±12 dB")
        let bass = Biquad.lowShelf(110, gainDB: 6, rate: rate)
        check(abs(bass.response(at: 20, rate: rate) - 6) < 0.6 && abs(bass.response(at: 8000, rate: rate)) < 0.1, "Bass shelf: +6 dB at 20 Hz, untouched at 8 kHz")
        let hp = Biquad.highPass(1000, rate: rate), lp = Biquad.lowPass(1000, rate: rate)
        check(abs(hp.response(at: 1000, rate: rate) + 3) < 0.2 && abs(lp.response(at: 1000, rate: rate) + 3) < 0.2, "Filters are −3 dB at their cutoff")

        // Limiter: a signal twice too loud never clips.
        var limiter = Limiter(); limiter.prepare(rate: rate)
        var peak: Float = 0
        for i in 0..<Int(rate) {
            var l = Float(2 * sin(2 * Double.pi * 440 * Double(i) / rate)), r = l
            limiter.process(&l, &r)
            if i > 480 { peak = max(peak, abs(l), abs(r)) }
        }
        check(peak <= 0.97, String(format: "Limiter holds a +6 dB overload under −0.3 dBFS (peak %.3f)", peak))

        // Night Mode: quiet up, loud down.
        func level(through c: inout Compressor, amplitude: Float) -> Float {
            c.prepare(rate: rate)
            var out: Float = 0
            for i in 0..<Int(rate) {
                var l = amplitude * Float(sin(2 * Double.pi * 300 * Double(i) / rate)), r = l
                c.process(&l, &r)
                if i > Int(rate * 0.5) { out = max(out, abs(l)) }
            }
            return out
        }
        var comp = Compressor()
        let quiet = level(through: &comp, amplitude: 0.01), loud = level(through: &comp, amplitude: 0.7)
        check(quiet > 0.015 && loud / quiet < 0.7 / 0.01 / 3, String(format: "Night Mode lifts quiet sound (×%.1f) and narrows the range (%.0f dB → %.0f dB)",
                                                                      quiet / 0.01, 20 * log10(0.7 / 0.01), 20 * log10(loud / quiet)))

        // The whole chain, offline.
        let p = Processor()
        p.prepare(rate: rate, maxFrames: 512)
        func run(_ sound: SoundSettings, volume: Double = 1, frequency: Double, left: Bool = true, right: Bool = true) -> (l: Double, r: Double) {
            p.prepare(rate: rate, maxFrames: 512)
            var req = Engine.Request(sound: sound, outputs: [])
            req.softwareVolume = volume
            p.stage(req, rate: rate)
            var el = 0.0, er = 0.0
            let n = 512
            for block in 0..<Int(rate) / n {
                for i in 0..<n {
                    let x = Float(0.1 * sin(2 * Double.pi * frequency * Double(block * n + i) / rate))
                    p.left[i] = left ? x : 0; p.right[i] = right ? x : 0
                }
                p.process(frames: n)
                if block > 20 { for i in 0..<n { el += Double(p.left[i] * p.left[i]); er += Double(p.right[i] * p.right[i]) } }
            }
            let ref = 0.01 / 2 * Double((Int(rate) / n - 21) * n)
            return (10 * log10(max(el, 1e-20) / ref), 10 * log10(max(er, 1e-20) / ref))
        }
        let flat = run(SoundSettings(), frequency: 1000)
        check(abs(flat.l) < 0.05 && abs(flat.r) < 0.05, String(format: "With nothing on, the chain passes sound unchanged (%.2f dB)", flat.l))
        var s = SoundSettings(); s.bassBoost = 6
        let low = run(s, frequency: 50), high = run(s, frequency: 5000)
        check(low.l - high.l > 4.5, String(format: "Bass Boost: 50 Hz is %.1f dB above 5 kHz", low.l - high.l))
        s = SoundSettings(); s.balance = -1
        let bal = run(s, frequency: 1000)
        check(bal.r < -60 && abs(bal.l) < 0.1, "Balance fully left silences the right side")
        s = SoundSettings(); s.mono = true
        let mono = run(s, frequency: 1000, right: false)
        check(abs(mono.l - mono.r) < 0.05 && abs(mono.l + 6.02) < 0.2, "Mono Audio plays a left-only sound on both sides, 6 dB down")
        s = SoundSettings(); s.crossfeed = true
        let cf = run(s, frequency: 300, right: false)
        check(cf.r > -16 && cf.r < -6, String(format: "Crossfeed sends a left-only sound to the right at %.1f dB", cf.r))
        let half = run(SoundSettings(), volume: 0.5, frequency: 1000)
        check(abs(half.l + 20) < 0.3, String(format: "Software volume at half is −20 dB, like macOS's curve (%.1f dB)", half.l))
        check(Processor.loudnessCurve(0) == 0 && abs(Processor.loudnessCurve(1) - 1) < 1e-9, "Software volume: 0 is silent, full is unity")
        s = SoundSettings(); s.volumeBoost = 6
        let boost = run(s, frequency: 1000)
        check(abs(boost.l - 6) < 0.3, String(format: "Volume Boost +6 dB adds 6 dB below the ceiling (%.1f dB)", boost.l))
        check(!SoundSettings().isActive, "With every setting off, the engine doesn't run")

        // Spatial Audio: Apple's renderer, measured.
        let sp = SpatialRenderer(rate: rate, mode: .fixed, room: .none, outputType: 1)
        check(sp.ok, "Apple's spatial renderer (AUSpatialMixer) starts for headphones")
        if sp.ok {
            let l = sp.impulseReport(rate: rate, leftOnly: true), r = sp.impulseReport(rate: rate, leftOnly: false)
            check(l.itdMicroseconds > 150 && l.itdMicroseconds < 400 && r.itdMicroseconds < -150 && r.itdMicroseconds > -400,
                  String(format: "Left speaker reaches the left ear first (%+.0f µs), right speaker the right ear (%+.0f µs)", l.itdMicroseconds, r.itdMicroseconds))
            check(l.ildDB > 4 && r.ildDB < -4 && abs(l.ildDB + r.ildDB) < 1.5, String(format: "Level between the ears: %+.1f / %+.1f dB, symmetric", l.ildDB, r.ildDB))
            check(sp.makeup > 0.5 && sp.makeup < 2, String(format: "Level matched to stereo (makeup %.2f)", sp.makeup))
        }
        let hall = SpatialRenderer(rate: rate, mode: .fixed, room: .large, outputType: 1)
        if hall.ok {
            let n = Int(rate)
            let a = UnsafeMutablePointer<Float>.allocate(capacity: n), b = UnsafeMutablePointer<Float>.allocate(capacity: n)
            for i in 0..<n { a[i] = 0; b[i] = 0 }
            a[0] = 1; b[0] = 1
            var done = 0
            while done < n { let k = min(512, n - done); hall.render(left: a + done, right: b + done, frames: k); done += k }
            var late = 0.0
            for i in Int(rate * 0.2)..<n { late += Double(a[i] * a[i] + b[i] * b[i]) }
            check(late > 1e-6, "Hall adds a room tail beyond 200 ms")
            a.deallocate(); b.deallocate()
        }
        let speakers = SpatialRenderer(rate: rate, mode: .fixed, room: .none, outputType: 2)
        check(speakers.ok, "Apple's spatial renderer starts for Mac speakers")

        // Volume keys
        let m = Model(); m.isDemo = true; m.settings = .defaults
        m.volume = 0.5; m.volumeKey(step: 1, mute: false)
        let up = m.volume
        m.volume = 0.5; m.volumeKey(step: -0.25, mute: false)
        let fine = m.volume
        m.volume = 1; m.volumeKey(step: 1, mute: false)
        check(abs(up - 0.5625) < 1e-9 && abs(fine - 0.484375) < 1e-9 && m.volume == 1, "Volume keys: 1/16 steps, ⌥⇧ quarter steps, stops at full")

        // Settings
        func decode(_ json: String) -> TimbreSettings? { try? JSONDecoder().decode(TimbreSettings.self, from: Data(json.utf8)) }
        check(decode("{}") == .defaults, "Empty settings → all defaults")
        let wild = decode(#"{"keySteps":7,"icon":"not.a.symbol","shortcut":"hyperKey","volumeKeys":"sometimes","showMicrophone":false,"future":1}"#)
        check(wild?.keySteps == 16 && wild?.icon == "waveform" && wild?.shortcut == .off && wild?.volumeKeys == .automatic && wild?.showMicrophone == false,
              "Nonsense values → defaults; good values and unknown keys from newer versions are handled")
        let sound = try? JSONDecoder().decode(SoundSettings.self, from: Data(#"{"eqGains":[40,-40,0],"bassBoost":99,"balance":-7,"spatial":"orbit"}"#.utf8))
        check(sound?.eqGains == EQ.presets[0].gains && sound?.bassBoost == 12 && sound?.balance == -1 && sound?.spatial == .off,
              "Stored sound settings are clamped to what the controls allow")
        var all = SoundSettings(); all.eqOn = true; all.eqGains = EQ.presets[3].gains; all.spatial = .headTracked; all.room = .medium; all.nightMode = true
        check((try? JSONDecoder().decode(SoundSettings.self, from: JSONEncoder().encode(all))) == all, "Every sound setting survives save → load")

        // Looks: defaults, unknown names from a newer version, and keeping the two looks to the same years.
        check(TimbreSettings.defaults.panelStyle == .automatic && TimbreSettings.defaults.barStyle == .automatic
              && TimbreSettings.defaults.matchStyles, "Both looks start on Automatic, matched")
        let future = decode(#"{"panelStyle":"visionOS","barStyle":"hologram","matchStyles":false,"keySteps":32}"#)
        check(future?.panelStyle == .automatic && future?.barStyle == .automatic && future?.matchStyles == false && future?.keySteps == 32,
              "A look this version doesn't know → Automatic, other settings kept")
        var lookAll = TimbreSettings(); lookAll.panelStyle = .platinum; lookAll.barStyle = .tahoe; lookAll.matchStyles = false
        check((try? JSONDecoder().decode(TimbreSettings.self, from: JSONEncoder().encode(lookAll))) == lookAll, "Looks survive save → load")
        var look = TimbreSettings()
        look.choosePanel(.platinum)
        let r1 = look.barStyle == .platinum
        look.choosePanel(.leopard)
        let r2 = look.barStyle == .aqua
        look.chooseBar(.aqua)
        let r3 = look.panelStyle == .leopard
        look.chooseBar(.yosemite)
        let r4 = look.panelStyle == .yosemite
        look.choosePanel(.bigSur)
        let r5 = look.barStyle == .yosemite
        look.chooseBar(.macintosh)
        let r6 = look.panelStyle == .macintosh
        check(r1 && r2 && r3 && r4 && r5 && r6, "Matched: picking a panel or a bar moves the other to the same years, and keeps one already there")
        look.matchStyles = false
        look.choosePanel(.glass)
        let u1 = look.panelStyle == .glass && look.barStyle == .macintosh
        look.chooseBar(.tahoe)
        let u2 = look.panelStyle == .glass && look.barStyle == .tahoe
        check(u1 && u2, "Not matched: each look changes alone")
        check(PanelStyle.allCases.filter { $0 != .automatic }.allSatisfy { !$0.matchingBar.matchingPanels.isEmpty }
              && BarStyle.allCases.allSatisfy { $0.resolved != .automatic && $0.size.width > 0 } && PanelStyle.automatic.resolved != .automatic,
              "Every look has a partner, and Automatic always resolves to a real look")
        check((0...4).map { SpeakerGlyph.waves(level: Double($0) / 4, muted: false) } == [0, 1, 2, 3, 3] && SpeakerGlyph.waves(level: 1, muted: true) == 0,
              "The volume bar's speaker shows no waves when silent or muted, then one, two or three")

        // Priority: order, new devices, decoding, and when Timbre steps in.
        func dev(_ uid: String, _ name: String) -> AudioDevice {
            AudioDevice(id: 0, uid: uid, name: name, transport: 0, outputChannels: 0, inputChannels: 1, isAggregate: false, kind: .other)
        }
        var pl = PriorityList()
        pl.learn([dev("mac", "MacBook Mic"), dev("usb", "USB Mic")])
        pl.learn([dev("pods", "AirPods"), dev("mac", "MacBook Mic (renamed)")])
        check(pl.order.map(\.uid) == ["mac", "usb", "pods"] && pl.order[0].name == "MacBook Mic (renamed)",
              "Priority: new devices join at the bottom, known ones keep their place and take new names")
        check(pl.best(among: ["pods", "usb"]) == "usb" && pl.best(among: ["pods", "mac"]) == "mac" && pl.best(among: ["other"]) == nil,
              "Priority: the highest connected device wins; none of yours connected → Timbre leaves it")
        pl.move("pods", by: -1); let m1 = pl.order.map(\.uid) == ["mac", "pods", "usb"]
        pl.move("pods", by: -5); let m2 = pl.order.map(\.uid) == ["pods", "mac", "usb"]
        pl.move("usb", by: 3); let m3 = pl.order.map(\.uid) == ["pods", "mac", "usb"]
        pl.promote("usb"); let m4 = pl.order.map(\.uid) == ["usb", "pods", "mac"] && pl.rank(of: "mac") == 3 && pl.rank(of: "x") == nil
        pl.forget("pods"); let m5 = pl.order.map(\.uid) == ["usb", "mac"]
        check(m1 && m2 && m3 && m4 && m5, "Priority: move up, move down, put first and forget, staying in bounds")
        let messy = try? JSONDecoder().decode(Priorities.self, from: Data(#"{"inputs":{"automatic":true,"order":[{"uid":"a","name":"A","symbol":"mic"},{"uid":"a","name":"A2","symbol":"mic"},{"uid":"","name":"?","symbol":"mic"}]},"outputs":7}"#.utf8))
        check(messy?.inputs.automatic == true && messy?.inputs.order.map(\.uid) == ["a"] && messy?.outputs == PriorityList(),
              "Priority: stored lists drop duplicates and blanks; a broken list → empty, not a crash")
        var clock = AutoSwitchClock()
        let t0 = Date()
        let c1 = clock.shouldApply(devices: ["mac"], now: t0)                                  // launch
        let c2 = clock.shouldApply(devices: ["mac"], now: t0.addingTimeInterval(1))            // nothing changed
        let c3 = clock.shouldApply(devices: ["mac", "pods"], now: t0.addingTimeInterval(10))   // AirPods connect
        let c4 = clock.shouldApply(devices: ["mac", "pods"], now: t0.addingTimeInterval(12))   // macOS still switching
        let c5 = clock.shouldApply(devices: ["mac", "pods"], now: t0.addingTimeInterval(20))   // you switch later
        clock.noteManualChoice(now: t0.addingTimeInterval(30))
        let c6 = clock.shouldApply(devices: ["mac", "pods"], now: t0.addingTimeInterval(31))
        let c7 = clock.shouldApply(devices: ["mac"], now: t0.addingTimeInterval(40))           // AirPods go away
        check(!c1 && !c2 && c3 && c4 && !c5 && !c6 && c7,
              "Auto-switch: never at launch, only when devices come or go (and while macOS settles); your own pick stays")

        // Symbols and parsing
        var symbols = TimbreSettings.icons.map(\.symbol) + ListeningMode.allCases.map(\.symbol) + Plugin.allCases.map(\.symbol)
        for k in [AudioDevice.Kind.builtInSpeakers, .builtInMic, .headphones, .airPods, .airPodsPro, .airPodsMax, .beats, .bluetooth, .usb, .display, .airPlay, .virtual, .multiOutput, .other] {
            symbols.append(AudioDevice(id: 0, uid: "", name: "", transport: 0, outputChannels: 2, inputChannels: 0, isAggregate: false, kind: k).symbol)
        }
        symbols += SpatialMode.allCases.map(SpatialPod.symbol) + ["person.and.arrow.left.and.arrow.right.outward", "mic", "iphone", "mic.badge.plus",
                    "hifispeaker.2", "app.dashed", "speaker.slash.fill", "plus.circle.fill", "chevron.up", "chevron.down", "xmark"]
        symbols += ["speaker.slash.fill", "speaker.wave.1.fill", "speaker.wave.2.fill", "speaker.wave.3.fill", "mic.fill", "mic.slash.fill",
                    "airpod.left", "airpod.right", "airpodpro.left", "airpodpro.right", "airpods.chargingcase.fill", "airpodspro.chargingcase.wireless.fill", "beats.earphones"]
        let missing = Set(symbols).filter { NSImage(systemSymbolName: $0, accessibilityDescription: nil) == nil }
        check(missing.isEmpty, "All \(Set(symbols).count) symbols exist on this macOS\(missing.isEmpty ? "" : ": missing \(missing.sorted())")")
        check(Headphones.address(fromAudioUID: "AA-BB-CC-DD-EE-FF:output") == "aabbccddeeff" && Headphones.address(fromAudioUID: "BuiltInSpeakerDevice") == nil,
              "Bluetooth addresses are read from audio device IDs, and only from those")
        print(failures == 0 ? "ALL PASSED" : "\(failures) FAILED")
    }

    // MARK: Live checks (this Mac's devices; everything is put back)

    static func liveTest() {
        var failures = 0
        func check(_ ok: Bool, _ text: String) { print((ok ? "PASS  " : "FAIL  ") + text); if !ok { failures += 1 } }
        let savedOut = AudioSystem.defaultDevice(input: false), savedIn = AudioSystem.defaultDevice(input: true)
        let savedAlerts = AudioSystem.systemOutputDevice()
        let savedVolume = AudioSystem.volume(savedOut), savedMute = AudioSystem.isMuted(savedOut)
        let hadGroup = MultiOutput.members()
        func restore() {
            if hadGroup.isEmpty { MultiOutput.remove() }
            AudioSystem.setDefaultOutput(savedOut)
            CA.setValue(CA.system, CA.address(kAudioHardwarePropertyDefaultSystemOutputDevice), savedAlerts)
            AudioSystem.setDefaultInput(savedIn)
            if let v = savedVolume { AudioSystem.setVolume(savedOut, v) }
            if let m = savedMute { AudioSystem.setMuted(savedOut, m) }
        }
        defer { restore() }

        let devices = AudioSystem.devices()
        check(!devices.isEmpty, "Core Audio lists \(devices.count) devices")
        check(devices.allSatisfy { !$0.uid.hasPrefix(Engine.aggregateUIDPrefix) }, "Timbre's private engine devices never show up in the lists")
        if let v = savedVolume {
            let target = v > 0.5 ? v - 0.05 : v + 0.05
            AudioSystem.setVolume(savedOut, target)
            usleep(150_000)
            let read = AudioSystem.volume(savedOut) ?? -1
            check(abs(read - target) < 0.02, String(format: "Output volume can be set and read back (%.3f → %.3f)", target, read))
            AudioSystem.setVolume(savedOut, v)
        } else {
            print("SKIP  the current output has no volume control of its own (Timbre's engine sets it)")
        }

        let outputs = devices.filter { $0.hasOutput && !$0.isMultiOutput && !$0.isAggregate }
        if outputs.count >= 2 {
            let pair = [outputs[0].uid, outputs[1].uid]
            let id = MultiOutput.set(pair)
            usleep(300_000)
            let members = MultiOutput.members()
            check(id != nil && AudioSystem.defaultDevice(input: false) == id, "A multi-output device of \(outputs[0].name) + \(outputs[1].name) becomes the output")
            check(Set(members) == Set(pair), "It holds exactly those two outputs (\(members.count))")
            let mo = id.flatMap(AudioSystem.device)
            check(mo?.kind == .multiOutput && mo?.isMultiOutput == true, "It's recognised as Timbre's multi-output device")
            MultiOutput.set([outputs[0].uid])
            usleep(300_000)
            check(MultiOutput.deviceID == nil && AudioSystem.defaultDevice(input: false) == outputs[0].id, "Unticking down to one output removes it and plays there")
        } else {
            print("SKIP  multi-output: needs two outputs (this Mac has \(outputs.count))")
        }
        restore()
        usleep(200_000)
        check(AudioSystem.defaultDevice(input: false) == savedOut && AudioSystem.defaultDevice(input: true) == savedIn
              && (savedVolume == nil || abs((AudioSystem.volume(savedOut) ?? -1) - savedVolume!) < 0.01), "Output, input and volume are back as they were")
        print(failures == 0 ? "ALL PASSED" : "\(failures) FAILED")
    }

    /// The real engine: a quiet tone played by another process must pass through Timbre's tap and chain.
    static func engineTest() {
        var failures = 0
        func check(_ ok: Bool, _ text: String) { print((ok ? "PASS  " : "FAIL  ") + text); if !ok { failures += 1 } }
        guard let out = AudioSystem.device(AudioSystem.defaultDevice(input: false)) else { print("No output"); return }
        // A 0.8 s, 440 Hz tone at −36 dBFS: easy to measure, barely audible.
        let tone = FileManager.default.temporaryDirectory.appendingPathComponent("timbre-tone-\(UUID().uuidString).wav")
        defer { try? FileManager.default.removeItem(at: tone) }
        writeTone(to: tone, seconds: 0.8, amplitude: 0.016)

        var s = SoundSettings(); s.eqOn = true; s.eqGains = EQ.presets[1].gains
        for spatial in [SpatialMode.off, .fixed] {
            s.spatial = spatial
            Engine.shared.apply(Engine.Request(sound: s, outputs: [out]))
            guard Engine.shared.state.isRunning else {
                check(false, "The engine starts on \(out.name): \(Engine.shared.state)")
                break
            }
            let before = Engine.shared.processor.framesProcessed
            let player = Process()
            player.executableURL = URL(fileURLWithPath: "/usr/bin/afplay")
            player.arguments = [tone.path]
            try? player.run()
            var heard: Float = 0
            let end = Date().addingTimeInterval(1.5)
            while Date() < end { spin(0.05); heard = max(heard, Engine.shared.processor.inputPeak) }
            player.waitUntilExit()
            let frames = Engine.shared.processor.framesProcessed - before
            check(frames > Int(Engine.shared.sampleRate * 0.5), "Spatial \(spatial.label): the engine ran on \(out.name) (\(frames) frames, adds \(String(format: "%.1f", Engine.shared.addedLatency ?? 0)) ms)")
            check(heard > 0.008, String(format: "Spatial %@: the tone came through the tap (peak %.4f)", spatial.label, heard))
        }
        Engine.shared.stop()
        check(!Engine.shared.state.isRunning && !AudioSystem.devices().contains { $0.uid.hasPrefix(Engine.aggregateUIDPrefix) },
              "Stopping removes the engine's private devices")
        print(failures == 0 ? "ALL PASSED" : "\(failures) FAILED")
    }

    /// Shows the volume bar in every look for a moment, on the screen with the pointer, and checks each window.
    @MainActor static func barsTest() {
        var failures = 0
        func check(_ ok: Bool, _ text: String) { print((ok ? "PASS  " : "FAIL  ") + text); if !ok { failures += 1 } }
        for style in BarStyle.allCases where style != .automatic {
            VolumeHUD.shared.styleOverride = style
            VolumeHUD.shared.show(level: 10.5 / 16, muted: false, device: "Test Output", position: .center)
            spin(0.5)
            let f = VolumeHUD.shared.frame ?? .zero
            check(VolumeHUD.shared.isVisible && f.size == style.size,
                  "\(style.name): the bar's window shows at \(Int(f.width)) × \(Int(f.height)) pt")
        }
        VolumeHUD.shared.hide()
        VolumeHUD.shared.styleOverride = nil
        print(failures == 0 ? "ALL PASSED" : "\(failures) FAILED")
    }

    /// Puts a real panel window on screen and dresses it in every look in turn, twice over, checking each time
    /// that the content fills the window, the corners, shadow and appearance are right, and the page still lays out.
    @MainActor static func panelLooksTest() {
        var failures = 0
        func check(_ ok: Bool, _ text: String) { print((ok ? "PASS  " : "FAIL  ") + text); if !ok { failures += 1 } }
        let model = Model.demo()
        model.staticLayout = false      // the live panel's scrolling layout, as in the app
        let size = NSSize(width: 320, height: 460)
        let panel = NSPanel(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.level = .popUpMenu
        panel.isReleasedWhenClosed = false
        let hosting = NSHostingView(rootView: RootView(model: model))
        hosting.sizingOptions = []
        hosting.frame = NSRect(origin: .zero, size: size)
        hosting.autoresizingMask = [.width, .height]
        if let screen = NSScreen.main {
            panel.setFrameOrigin(NSPoint(x: screen.visibleFrame.maxX - size.width - 12, y: screen.visibleFrame.maxY - size.height - 8))
        }
        let looks = PanelStyle.allCases.filter { $0 != .automatic }
        for (round, list) in [looks, looks.reversed()].enumerated() {
            for look in list {
                model.settings.panelStyle = look
                dressPanel(panel, hosting: hosting, look: look, glassRadius: 22)
                panel.orderFrontRegardless()
                spin(0.25)
                let inWindow = hosting.window === panel
                let fills = hosting.convert(hosting.bounds, to: nil).size == panel.contentView?.bounds.size
                let radius = hosting.layer?.cornerRadius ?? -1
                let shadow = panel.hasShadow == (look != .macintosh && look != .platinum)
                let light = (panel.appearance?.name == .aqua) == look.forcesLight
                check(inWindow && fills && radius == panelCornerRadius(look, glass: 22) && shadow && light,
                      "\(look.name)\(round == 1 ? " (again, coming back)" : ""): content fills the window, corners \(Int(radius)) pt, shadow \(panel.hasShadow ? "on" : "off")\(look.forcesLight ? ", light" : "")")
            }
        }
        model.homeHeight = 0
        model.page = .advanced
        spin(0.2)
        model.page = .main
        spin(0.3)
        check(hosting.window === panel && model.homeHeight > 200,
              "The page still lays out and reports its height after every change (\(Int(model.homeHeight)) pt)")
        panel.orderOut(nil)
        print(failures == 0 ? "ALL PASSED" : "\(failures) FAILED")
    }

    /// Live: makes macOS's microphone something lower on a test priority list, then checks Timbre puts back the
    /// first choice. Needs two microphones. Your microphone and your saved lists are put back afterwards.
    @MainActor static func priorityTest() {
        var failures = 0
        func check(_ ok: Bool, _ text: String) { print((ok ? "PASS  " : "FAIL  ") + text); if !ok { failures += 1 } }
        let savedLists = UserDefaults.standard.data(forKey: Priorities.key)
        let originalInput = AudioSystem.defaultDevice(input: true)
        defer {
            AudioSystem.setDefaultInput(originalInput)
            if let savedLists { UserDefaults.standard.set(savedLists, forKey: Priorities.key) } else { UserDefaults.standard.removeObject(forKey: Priorities.key) }
            print(failures == 0 ? "ALL PASSED" : "\(failures) FAILED")
        }
        let m = Model()
        m.refreshDevices()
        guard m.inputs.count >= 2 else { print("SKIP  needs two microphones (found \(m.inputs.count))"); return }
        let first = m.inputs[0], second = m.inputs[1]
        var p = Priorities()
        p.inputs.automatic = true
        p.inputs.learn([first, second])
        m.priorities = p
        _ = m.autoSwitch.shouldApply(devices: ["(before)"])          // as if a device had just come or gone
        AudioSystem.setDefaultInput(second.id)                         // macOS picks the newcomer
        spin(0.4)
        m.refreshDevices()
        check(m.input?.uid == second.uid, "macOS's microphone set to the 2nd choice")
        let switched = m.applyPriorities()
        spin(0.4)
        check(AudioSystem.defaultDevice(input: true) == first.id && switched.first?.rank == 1,
              "Timbre puts back the 1st choice after devices change")
        m.chooseInput(second)
        spin(0.3)
        check(m.applyPriorities().isEmpty && AudioSystem.defaultDevice(input: true) == second.id,
              "A microphone you pick yourself stays")
    }

    /// Live: per-app volume. Plays a quiet tone with afplay, gives afplay a tap of its own, and checks its sound
    /// arrives on that tap, goes silent when muted and comes back, without the engine restarting.
    static func appsTest() {
        var failures = 0
        func check(_ ok: Bool, _ text: String) { print((ok ? "PASS  " : "FAIL  ") + text); if !ok { failures += 1 } }
        defer { Engine.shared.stop(); print(failures == 0 ? "ALL PASSED" : "\(failures) FAILED") }
        print("Running \(Bundle.main.bundlePath) \(Version.current.description)")
        guard let out = AudioSystem.device(AudioSystem.defaultDevice(input: false)) else { print("No output"); return }
        let tone = FileManager.default.temporaryDirectory.appendingPathComponent("timbre-app-tone-\(UUID().uuidString).wav")
        defer { try? FileManager.default.removeItem(at: tone) }
        writeTone(to: tone, seconds: 4.2, amplitude: 0.016)          // −36 dBFS: barely audible
        let player = Process()
        player.executableURL = URL(fileURLWithPath: "/usr/bin/afplay")
        player.arguments = [tone.path]
        try? player.run()
        defer { if player.isRunning { player.terminate() } }
        var object: AudioObjectID?
        for _ in 0..<30 where object == nil { spin(0.05); object = CA.processObject(pid: player.processIdentifier) }
        guard let object else { check(false, "afplay shows up in Core Audio's process list"); return }
        check(true, "afplay shows up in Core Audio's process list")

        let p = Engine.shared.processor
        // own: the tone on afplay's tap; out: what it adds to the mix after its volume; mix: everything Timbre plays;
        // others: every other app's sound (the shared tap). With other apps playing, the mix can't show afplay alone.
        func listen(_ seconds: Double) -> (own: Float, out: Float, mix: Float, others: Float) {
            var own: Float = 0, out: Float = 0, mix: Float = 0, others: Float = 0
            let end = Date().addingTimeInterval(seconds)
            spin(0.45)                                              // let the last change glide in, and the meter fall
            while Date() < end {
                spin(0.03)
                own = max(own, p.tapPeaks[1]); out = max(out, p.tapOutPeaks[1]); mix = max(mix, p.inputPeak); others = max(others, p.tapPeaks[0])
            }
            return (own, out, mix, others)
        }
        var app = Engine.AppStream(key: "afplay", objects: [object], volume: 1, muted: false)
        var r = Engine.Request(sound: SoundSettings(), outputs: [out])
        r.apps = [app]
        Engine.shared.apply(r)
        guard Engine.shared.state.isRunning else { check(false, "The engine starts with a tap for afplay: \(Engine.shared.state)"); return }
        check(Engine.shared.tappedApps == ["afplay"], "afplay gets a tap of its own, apart from everything else")
        let full = listen(0.5)
        check(full.own > 0.008 && full.out > 0.008 && full.mix > 0.008,
              String(format: "At full volume its tone arrives on its own tap and plays (tap %.4f, into the mix %.4f, mix %.4f)", full.own, full.out, full.mix))
        let framesBefore = p.framesProcessed
        app.muted = true; r.apps = [app]
        Engine.shared.apply(r)
        let muted = listen(0.5)
        check(muted.own > 0.008 && muted.out < full.out * 0.1,
              String(format: "Muted: still on its tap, but out of the mix (tap %.4f, into the mix %.4f)", muted.own, muted.out))
        let quiet = full.others < 0.002 && muted.others < 0.002
        if quiet {
            check(muted.mix < full.mix * 0.1, String(format: "…and what Timbre plays goes silent (mix %.4f)", muted.mix))
        } else {
            print(String(format: "SKIP  other apps are playing (%.4f), so the whole mix can't show afplay alone", max(full.others, muted.others)))
        }
        app.muted = false; app.volume = 0.5; r.apps = [app]
        Engine.shared.apply(r)
        let half = listen(0.5)
        let expected = Float(Processor.loudnessCurve(0.5))
        check(half.out > full.out * expected * 0.5 && half.out < full.out * expected * 2,
              String(format: "At 50%%: about %.0f dB quieter, as macOS's volume curve (into the mix %.4f)", 20 * log10(Double(max(half.out, 1e-9) / max(full.out, 1e-9))), half.out))
        if quiet && half.others < 0.002 {
            check(half.mix > full.mix * expected * 0.5 && half.mix < full.mix * expected * 2, String(format: "…and so is what Timbre plays (mix %.4f)", half.mix))
        }
        check(Engine.shared.state.isRunning && p.framesProcessed > framesBefore && Engine.shared.tappedApps == ["afplay"],
              "Volume and mute changes didn't restart the engine")
        player.terminate()
        player.waitUntilExit()
        Engine.shared.stop()
        spin(0.3)
        let leftovers = AudioSystem.allDeviceIDs().filter { (CA.string($0, CA.address(kAudioDevicePropertyDeviceUID)) ?? "").hasPrefix(Engine.aggregateUIDPrefix) }
        check(leftovers.isEmpty, "Nothing left behind once it stops")
    }

    /// Live: Sound Pro. Reads every device's settings, swaps left and right and back, and makes and removes a
    /// combined microphone. Everything is put back as it was.
    static func proTest() {
        var failures = 0
        func check(_ ok: Bool, _ text: String) { print((ok ? "PASS  " : "FAIL  ") + text); if !ok { failures += 1 } }
        defer { print(failures == 0 ? "ALL PASSED" : "\(failures) FAILED") }
        // A run that was cut short may have left its test device behind.
        for d in AudioSystem.devices() where CombinedMics.isTimbreMade(d) && d.name == "Timbre Test Microphones" { CombinedMics.remove(d) }
        let devices = AudioSystem.devices()
        for (i, d) in devices.enumerated() {
            for input in [false, true] where input ? d.hasInput : d.hasOutput {
                let f = ProAudio.formats(d.id, input: input)
                let src = ProAudio.sources(d.id, input: input)
                let ch = ProAudio.channelVolumes(d.id, input: input)
                let ms = ProAudio.latency(d.id, input: input)
                print(String(format: "      device %d %@: %@ · %d format(s) · %d source(s) · %d channel volume(s) · %@", i + 1, input ? "in " : "out",
                             f.current?.detail ?? "format ?", f.choices.count, src.choices.count, ch.count, ms.map { String(format: "%.1f ms", $0) } ?? "latency ?"))
            }
        }
        check(!devices.isEmpty, "Read formats, sources, channels and latency for all \(devices.count) devices")
        if let out = AudioSystem.device(AudioSystem.defaultDevice(input: false)), let pair = ProAudio.stereoPair(out.id), pair.settable, out.outputChannels == 2 {
            ProAudio.setStereoPair(out.id, left: pair.right, right: pair.left)
            spin(0.2)
            let swapped = ProAudio.stereoPair(out.id)
            ProAudio.setStereoPair(out.id, left: pair.left, right: pair.right)
            spin(0.2)
            let back = ProAudio.stereoPair(out.id)
            check(swapped?.left == pair.right && back?.left == pair.left && back?.right == pair.right, "Swap left and right on the output, then back")
        } else {
            print("SKIP  the output can't swap left and right")
        }
        // Continuity (iPhone) microphones take a while to wake: test with the others when there are two.
        let all = devices.filter { $0.hasInput && !$0.isAggregate }
        let quick = all.filter { $0.transport != kAudioDeviceTransportTypeContinuityCaptureWireless && $0.transport != kAudioDeviceTransportTypeContinuityCaptureWired }
        let mics = quick.count >= 2 ? quick : all
        guard mics.count >= 2 else { print("SKIP  combining needs two microphones"); return }
        print("      combining \(mics[0].inputChannels) + \(mics[1].inputChannels) channels")
        guard let id = CombinedMics.create(name: "Timbre Test Microphones", members: mics.prefix(2).map(\.uid)) else {
            check(false, "Make a combined microphone"); return
        }
        defer { if let d = AudioSystem.device(id), CombinedMics.isTimbreMade(d) { CombinedMics.remove(d) } }
        spin(0.5)
        let made = AudioSystem.device(id)
        let channels = mics.prefix(2).reduce(0) { $0 + $1.inputChannels }
        check(made.map { CombinedMics.isTimbreMade($0) && $0.inputChannels == channels && ProAudio.members(id).count == 2 } ?? false,
              "A combined microphone appears with both microphones' \(channels) channels")
        check(ProAudio.clockMember(id) == mics.prefix(2).first(where: { !$0.isBluetooth })?.uid ?? mics[0].uid,
              "Its clock is the built-in or wired microphone")
        if let made { CombinedMics.remove(made) }
        spin(0.5)
        check(AudioSystem.device(id) == nil && !AudioSystem.devices().contains(where: CombinedMics.isTimbreMade), "Removed again, nothing left behind")
        let foreign = AudioDevice(id: 0, uid: "com.apple.something", name: "", transport: 0, outputChannels: 0, inputChannels: 2, isAggregate: true, kind: .other)
        check(!CombinedMics.remove(foreign), "Timbre never removes a combined device it didn't make")
    }

    /// Live: muting every microphone, the mute shortcut, and each output's own sound. Puts everything back.
    static func micTest() {
        var failures = 0
        func check(_ ok: Bool, _ text: String) { print((ok ? "PASS  " : "FAIL  ") + text); if !ok { failures += 1 } }
        defer { print(failures == 0 ? "ALL PASSED" : "\(failures) FAILED") }
        let mics = AudioSystem.devices().filter { $0.hasInput && !$0.isAggregate }
        struct Before { let id: AudioObjectID; let muted: Bool?; let volume: Double? }
        let before = mics.map { d in
            Before(id: d.id, muted: AudioSystem.canMute(d.id, input: true) ? AudioSystem.isMuted(d.id, input: true) : nil,
                   volume: AudioSystem.hasVolume(d.id, input: true) ? AudioSystem.volume(d.id, input: true) : nil)
        }
        let savedKey = UserDefaults.standard.object(forKey: "micMute.savedVolumes")
        defer {
            for b in before {
                if let m = b.muted { AudioSystem.setMuted(b.id, m, input: true) }
                if let v = b.volume { AudioSystem.setVolume(b.id, v, input: true) }
            }
            if let savedKey { UserDefaults.standard.set(savedKey, forKey: "micMute.savedVolumes") }
            else { UserDefaults.standard.removeObject(forKey: "micMute.savedVolumes") }
        }
        let cannot = MicMute.apply(true)
        spin(0.3)
        let silent = mics.filter { d in !cannot.contains(where: { $0.uid == d.uid }) }.allSatisfy { d in
            AudioSystem.canMute(d.id, input: true) ? AudioSystem.isMuted(d.id, input: true) == true : (AudioSystem.volume(d.id, input: true) ?? 1) < 0.001
        }
        check(silent, "Mute every microphone: \(mics.count - cannot.count) of \(mics.count) muted" + (cannot.isEmpty ? "" : " (\(cannot.count) has no mute or volume)"))
        for d in cannot { print("      can't mute: \(d.kind) · \(d.transportLabel)") }
        MicMute.apply(false)
        spin(0.3)
        let back = zip(mics, before).allSatisfy { d, b in
            (b.muted == nil || AudioSystem.isMuted(d.id, input: true) == b.muted) &&
            (b.volume == nil || abs((AudioSystem.volume(d.id, input: true) ?? -1) - b.volume!) < 0.02)
        }
        check(back, "Unmute puts every microphone's mute and volume back as they were")

        let free = HotKey.shared
        free.registerMic(.ctrlOptCmdM)
        check(free.micAvailable, "The mute shortcut ⌃⌥⌘M registers")
        free.registerMic(.off)
        check(free.micAvailable, "…and unregisters")

        let key = SoundStore.perOutputKey
        let saved = UserDefaults.standard.object(forKey: key)
        defer { if let saved { UserDefaults.standard.set(saved, forKey: key) } else { UserDefaults.standard.removeObject(forKey: key) } }
        var a = SoundSettings(); a.eqOn = true; a.bassBoost = 4
        var b = SoundSettings(); b.mono = true
        SoundStore.save(a, for: "test.out.a"); SoundStore.save(b, for: "test.out.b")
        check(SoundStore.load(for: "test.out.a") == a && SoundStore.load(for: "test.out.b") == b && SoundStore.load(for: "test.out.c") == nil,
              "Each output keeps its own sound")

        // Switching output with Remember for each output on (outputs made up; your sound put back afterwards).
        let soundSaved = UserDefaults.standard.object(forKey: SoundStore.key)
        defer { if let soundSaved { UserDefaults.standard.set(soundSaved, forKey: SoundStore.key) } else { UserDefaults.standard.removeObject(forKey: SoundStore.key) } }
        UserDefaults.standard.removeObject(forKey: key)
        let m = Model()
        m.settings.soundPerOutput = true
        func fake(_ uid: String) -> AudioDevice {
            AudioDevice(id: 0, uid: uid, name: uid, transport: 0, outputChannels: 2, inputChannels: 0, isAggregate: false, kind: .other)
        }
        m.output = fake("test.headphones"); m.followOutputSound()
        m.updateSound { $0 = a }
        m.output = fake("test.speakers"); m.followOutputSound()
        let carried = m.sound == a
        m.updateSound { $0 = b }
        m.output = fake("test.headphones"); m.followOutputSound()
        let backToA = m.sound == a
        m.output = fake("test.speakers"); m.followOutputSound()
        check(carried && backToA && m.sound == b,
              "Switching output loads that output's own sound (a new output starts from the current one)")
    }

    static func writeTone(to url: URL, seconds: Double, amplitude: Double, rate: Int = 48_000) {
        let n = Int(Double(rate) * seconds)
        var data = Data()
        func u32(_ v: UInt32) { withUnsafeBytes(of: v.littleEndian) { data.append(contentsOf: $0) } }
        func u16(_ v: UInt16) { withUnsafeBytes(of: v.littleEndian) { data.append(contentsOf: $0) } }
        data.append(contentsOf: Array("RIFF".utf8)); u32(UInt32(36 + n * 4)); data.append(contentsOf: Array("WAVEfmt ".utf8))
        u32(16); u16(1); u16(2); u32(UInt32(rate)); u32(UInt32(rate * 4)); u16(4); u16(16)
        data.append(contentsOf: Array("data".utf8)); u32(UInt32(n * 4))
        for i in 0..<n {
            let fade = min(1, Double(min(i, n - i)) / (0.01 * Double(rate)))
            let v = Int16(amplitude * fade * sin(2 * Double.pi * 440 * Double(i) / Double(rate)) * 32767)
            u16(UInt16(bitPattern: v)); u16(UInt16(bitPattern: v))
        }
        try? data.write(to: url)
    }

    // MARK: Updates

    @MainActor static func updatesTest() {
        var failures = 0
        func check(_ ok: Bool, _ text: String) { print((ok ? "PASS  " : "FAIL  ") + text); if !ok { failures += 1 } }
        func v(_ t: String) -> Version { Version(t)! }

        check(Version("v1.3.0")?.parts == [1, 3, 0] && v("1.10") > v("1.9") && v("2") > v("1.99.99") && v("1.3") == v("1.3.0"),
              "Versions compare part by part (1.10 > 1.9, 1.3 = 1.3.0)")
        check(Version("1.x") == nil && Version("") == nil && Version("1..2") == nil && Version("-1") == nil, "Nonsense versions are refused")

        let base = "https://github.com/Ranbo-codez/Timbre/releases/download"
        let sample = """
        [{"tag_name":"v1.1.0","name":"Timbre 1.1","body":"### New\\n- **Voice** effects\\nSHA-256 of Timbre.dmg: `x`","draft":false,"prerelease":false,
          "published_at":"2027-01-02T10:00:00Z","assets":[{"name":"Timbre.dmg","size":10,"browser_download_url":"\(base)/v1.1.0/Timbre.dmg"},
          {"name":"Timbre.dmg.sig","size":89,"browser_download_url":"\(base)/v1.1.0/Timbre.dmg.sig"}]},
         {"tag_name":"v1.5.0","draft":true,"assets":[{"name":"Timbre.dmg","browser_download_url":"\(base)/v1.5.0/Timbre.dmg"}]},
         {"tag_name":"v1.6.0-beta","prerelease":true,"assets":[{"name":"Timbre.dmg","browser_download_url":"\(base)/v1.6.0/Timbre.dmg"}]},
         {"tag_name":"v1.4.5","assets":[{"name":"Timbre.dmg","browser_download_url":"https://evil.example/Timbre.dmg"}]},
         {"tag_name":"v1.3.5","assets":[{"name":"Other.zip","browser_download_url":"\(base)/v1.3.5/Other.zip"}]},
         {"tag_name":"v1.0.0","assets":[{"name":"Timbre.dmg","size":5,"browser_download_url":"\(base)/v1.0.0/Timbre.dmg"},
          {"name":"Timbre.dmg.sig","size":89,"browser_download_url":"\(base)/v1.0.0/Timbre.dmg.sig"}]},
         {"tag_name":"v1.10.0","assets":[{"name":"Timbre.dmg","browser_download_url":"\(base)/v1.10.0/Timbre.dmg"}]}]
        """
        let parsed = ReleaseFeed.parse(Data(sample.utf8)) ?? []
        check(parsed.map(\.id) == ["1.10.0", "1.1.0", "1.0.0"], "The feed keeps published releases with a Timbre.dmg from this repository, newest first (\(parsed.map(\.id)))")
        check(parsed.first { $0.id == "1.1.0" }?.isCheckable == true && parsed.first { $0.id == "1.10.0" }?.isCheckable == false,
              "Signed releases can be checked; an unsigned one can't")
        check(ReleaseFeed.parse(Data("{\"message\":\"rate limited\"}".utf8)) == nil, "An error answer from GitHub isn't mistaken for a list")
        check(VersionRow.summary("### New\n- **Voice** effects\nSHA-256 of Timbre.dmg: `x`") == ["Voice effects"], "Release notes are summarised as plain text")

        let k = Curve25519.Signing.PrivateKey(), other = Curve25519.Signing.PrivateKey()
        let dmg = Data((0..<4096).map { UInt8($0 % 251) })
        let sig = Data(((try? k.signature(for: dmg))?.base64EncodedString() ?? "").utf8)
        var tampered = dmg; tampered[100] ^= 1
        check(UpdateTrust.problem(dmg: dmg, version: v("1.1.0"), signature: sig, key: k.publicKey) == nil, "A correctly signed release passes")
        check(UpdateTrust.problem(dmg: tampered, version: v("1.1.0"), signature: sig, key: k.publicKey) != nil, "One changed byte is refused")
        check(UpdateTrust.problem(dmg: dmg, version: v("1.1.0"), signature: sig, key: other.publicKey) != nil, "A signature from another key is refused")
        check(UpdateTrust.problem(dmg: dmg, version: v("1.1.0"), signature: nil, key: k.publicKey) != nil, "A release without a signature is refused")
        check(UpdateTrust.problem(dmg: dmg, version: v("0.9.0"), signature: sig, key: k.publicKey) != nil, "A version from before Timbre existed is refused")
        check(UpdateTrust.releaseKey != nil, "Timbre's release key is built in")
        if let path = argument(after: "--selftest-updates"), !path.hasPrefix("--"),
           let real = FileManager.default.contents(atPath: path), let realSig = FileManager.default.contents(atPath: path + ".sig") {
            check(UpdateTrust.problem(dmg: real, version: Version.current, signature: realSig, key: UpdateTrust.releaseKey) == nil,
                  "The release DMG at \((path as NSString).lastPathComponent) is signed with Timbre's release key")
        }

        let m = Model()
        m.isDemo = true
        m.settings = .defaults
        m.currentVersion = v("1.0.0")
        m.ignoredUpdate = nil
        m.releases = parsed
        check(m.availableUpdate?.id == "1.1.0" && m.showUpdateCard, "With 1.0.0 installed, 1.1.0 is offered (1.10.0 is unsigned, so it isn't)")
        m.ignoredUpdate = "1.1.0"
        check(!m.showUpdateCard && m.availableUpdate?.id == "1.1.0", "Ignore hides the box for that version; the Updates page still offers it")
        m.ignoredUpdate = nil; m.settings.checkForUpdates = false
        check(!m.showUpdateCard, "No box when update checks are off")
        let d = TimbreSettings.defaults
        check(d.checkForUpdates && d.showUpdateNotice && !d.autoInstallUpdates, "By default Timbre checks and shows updates, and doesn't install by itself")
        check(Updater.cantReplace(URL(fileURLWithPath: "/private/var/folders/x/AppTranslocation/ABC/d/Timbre.app")) != nil
              && Updater.cantReplace(URL(fileURLWithPath: "/Volumes/Timbre/Timbre.app")) != nil
              && Updater.cantReplace(URL(fileURLWithPath: "/System/Applications/Timbre.app")) != nil,
              "Won't try to update a copy running from the disk image, a quarantine copy or a folder it can't write to")

        let fm = FileManager.default
        let t2 = fm.temporaryDirectory.appendingPathComponent("timbre-swap-\(UUID().uuidString)")
        try? fm.createDirectory(at: t2.appendingPathComponent("Timbre.app/Contents"), withIntermediateDirectories: true)
        let swap = Process()
        swap.executableURL = URL(fileURLWithPath: "/bin/sh")
        swap.arguments = ["-c", Updater.swapScript, "t", "0", t2.appendingPathComponent("missing.app").path,
                          t2.appendingPathComponent("Timbre.app").path, t2.appendingPathComponent(".old.app").path, "0"]
        swap.standardError = FileHandle.nullDevice
        try? swap.run(); swap.waitUntilExit()
        check(fm.fileExists(atPath: t2.appendingPathComponent("Timbre.app/Contents").path) && !fm.fileExists(atPath: t2.appendingPathComponent(".old.app").path),
              "If the new copy can't be moved in, the old one is put back")
        try? fm.removeItem(at: t2)

        // Local installs: a DMG made from this build, signed with a test key, served from file URLs.
        local: do {
            let u = Updater.shared
            u.persist = false
            let folder = fm.temporaryDirectory.appendingPathComponent("timbre-install-\(UUID().uuidString)", isDirectory: true)
            try? fm.createDirectory(at: folder, withIntermediateDirectories: true)
            defer { try? fm.removeItem(at: folder) }
            let target = folder.appendingPathComponent("Timbre.app")
            _ = Updater.run("/usr/bin/ditto", [Bundle.main.bundleURL.path, target.path])
            func installed() -> String? { NSDictionary(contentsOf: target.appendingPathComponent("Contents/Info.plist"))?["CFBundleShortVersionString"] as? String }
            func install(_ r: Release) -> String? {
                var result: Result<Void, Updater.InstallError>?
                u.install(r, over: target, relaunch: false) { result = $0 }
                let deadline = Date().addingTimeInterval(120)
                while result == nil && Date() < deadline { spin(0.1) }
                if case .failure(.failed(let m)) = result { return m }
                return result == nil ? "timed out" : nil
            }
            func leftovers() -> [String] { ((try? fm.contentsOfDirectory(atPath: folder.path)) ?? []).filter { $0.hasPrefix(".Timbre") } }
            let lab = folder.appendingPathComponent("feed", isDirectory: true)
            let stage = lab.appendingPathComponent("stage", isDirectory: true)
            try? fm.createDirectory(at: stage, withIntermediateDirectories: true)
            _ = Updater.run("/usr/bin/ditto", [Bundle.main.bundleURL.path, stage.appendingPathComponent("Timbre.app").path])
            let goodDMG = lab.appendingPathComponent("good.dmg"), badDMG = lab.appendingPathComponent("bad.dmg")
            _ = Updater.run("/usr/bin/hdiutil", ["create", "-quiet", "-volname", "Timbre", "-srcfolder", stage.path, "-fs", "HFS+", "-format", "UDZO", "-ov", goodDMG.path])
            let testKey = Curve25519.Signing.PrivateKey()
            guard let good = fm.contents(atPath: goodDMG.path), let goodSig = try? testKey.signature(for: good) else {
                check(false, "A test DMG could be made"); break local
            }
            var bad = good; bad[bad.count / 2] ^= 0xFF
            fm.createFile(atPath: badDMG.path, contents: bad)
            let goodSigFile = lab.appendingPathComponent("good.sig"), wrongSigFile = lab.appendingPathComponent("wrong.sig")
            fm.createFile(atPath: goodSigFile.path, contents: Data(goodSig.base64EncodedString().utf8))
            fm.createFile(atPath: wrongSigFile.path, contents: Data(((try? other.signature(for: good))?.base64EncodedString() ?? "").utf8))
            func feed(_ tag: String, _ dmgFile: URL, _ sigFile: URL) -> URL {
                let json = """
                [{"tag_name":"\(tag)","assets":[{"name":"Timbre.dmg","browser_download_url":"\(dmgFile.absoluteString)"},
                  {"name":"Timbre.dmg.sig","browser_download_url":"\(sigFile.absoluteString)"}]}]
                """
                let f = lab.appendingPathComponent("feed-\(UUID().uuidString).json")
                fm.createFile(atPath: f.path, contents: Data(json.utf8))
                return f
            }
            func release(from feedFile: URL) -> Release? {
                u.useForTesting(feed: feedFile, key: testKey.publicKey)
                var done = false
                u.check { _ in done = true }
                let deadline = Date().addingTimeInterval(10)
                while !done && Date() < deadline { spin(0.05) }
                return u.releases.first
            }
            let current = Version.current.description
            if let r = release(from: feed("v\(current)", goodDMG, goodSigFile)) {
                let error = install(r)
                check(error == nil && installed() == current, "Installing a signed \(current): checked against the key and swapped in (now \(installed() ?? "?"))\(error.map { ": " + $0 } ?? "")")
                check(leftovers().isEmpty, "Nothing is left behind after an install")
            }
            fm.createFile(atPath: target.appendingPathComponent("Contents/marker").path, contents: Data())
            func refused(_ label: String, _ feedFile: URL, expect: String) {
                guard let r = release(from: feedFile) else { check(false, label + " (no release)"); return }
                let error = install(r)
                check(error?.contains(expect) == true && fm.fileExists(atPath: target.appendingPathComponent("Contents/marker").path) && leftovers().isEmpty,
                      label + " — refused, nothing changed (\(error ?? "it was installed!"))")
            }
            refused("A tampered DMG", feed("v\(current)", badDMG, goodSigFile), expect: "isn't signed with Timbre's release key")
            refused("A DMG signed with another key", feed("v\(current)", goodDMG, wrongSigFile), expect: "isn't signed with Timbre's release key")
            let fakeVersion = "\(Version.current.parts.first ?? 1).99.0"
            let fakeSig = lab.appendingPathComponent("fake.sig")
            fm.createFile(atPath: fakeSig.path, contents: Data(goodSig.base64EncodedString().utf8))
            refused("A signed DMG whose app isn't the version the release claims", feed("v\(fakeVersion)", goodDMG, fakeSig), expect: "different version")
            u.useForTesting(feed: ReleaseFeed.api, key: UpdateTrust.releaseKey)
        }
        print(failures == 0 ? "All update checks passed" : "\(failures) check(s) failed")
    }

    // MARK: Release signing

    /// Makes a new release key: the private half (base64) on standard output, for piping straight into the
    /// keychain, and the public half on standard error, for UpdateTrust.releaseKeyBase64. Run once.
    static func makeReleaseKey() {
        let key = Curve25519.Signing.PrivateKey()
        FileHandle.standardOutput.write(Data((key.rawRepresentation.base64EncodedString() + "\n").utf8))
        FileHandle.standardError.write(Data("public key: \(key.publicKey.rawRepresentation.base64EncodedString())\n".utf8))
    }

    /// Signs a release DMG: reads the private key (base64) from standard input, never from arguments or files,
    /// and writes `<file>.sig`. Refuses if the key doesn't match the public key built into this copy of Timbre.
    static func signUpdate(_ path: String) -> Bool {
        let input = String(decoding: FileHandle.standardInput.readDataToEndOfFile(), as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        guard let raw = Data(base64Encoded: input), let key = try? Curve25519.Signing.PrivateKey(rawRepresentation: raw) else {
            print("No release key on standard input."); return false
        }
        guard key.publicKey.rawRepresentation == UpdateTrust.releaseKey?.rawRepresentation else {
            print("That key doesn't match the release key built into Timbre."); return false
        }
        guard let dmg = FileManager.default.contents(atPath: path), let signature = try? key.signature(for: dmg) else {
            print("Couldn't read \(path)."); return false
        }
        let sig = signature.base64EncodedString() + "\n"
        guard let publicKey = UpdateTrust.releaseKey, publicKey.isValidSignature(signature, for: dmg),
              FileManager.default.createFile(atPath: path + ".sig", contents: Data(sig.utf8)) else {
            print("Signing failed."); return false
        }
        print("Signed \(path) → \(path).sig (verified with the built-in public key)")
        return true
    }

    // MARK: Pictures

    static func menuBarTest(dir: String) {
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        let cell = NSSize(width: 44, height: 24)
        let icons = TimbreSettings.icons
        let sheet = NSImage(size: NSSize(width: cell.width * CGFloat(icons.count) + 80, height: cell.height * 2), flipped: true) { _ in
            for (row, marked) in [false, true].enumerated() {
                for (i, icon) in icons.enumerated() {
                    let img = MenuBarIcon.image(symbol: icon.symbol, marked: marked)
                    let tinted = NSImage(size: img.size, flipped: false) { r in
                        img.draw(in: r); NSColor.white.set(); r.fill(using: .sourceAtop); return true
                    }
                    tinted.draw(in: NSRect(x: CGFloat(i) * cell.width + (cell.width - img.size.width) / 2,
                                           y: CGFloat(row) * cell.height + (cell.height - img.size.height) / 2,
                                           width: img.size.width, height: img.size.height))
                }
                let label = NSAttributedString(string: "62%", attributes: [.font: NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .regular), .foregroundColor: NSColor.white])
                label.draw(at: NSPoint(x: cell.width * CGFloat(icons.count) + 8, y: CGFloat(row) * cell.height + 3))
            }
            return true
        }
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(sheet.size.width * 3), pixelsHigh: Int(sheet.size.height * 3),
                                   bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        rep.size = sheet.size
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSColor(white: 0.12, alpha: 1).setFill(); NSRect(origin: .zero, size: sheet.size).fill()
        sheet.draw(at: .zero, from: .zero, operation: .sourceOver, fraction: 1)
        NSGraphicsContext.restoreGraphicsState()
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: dir + "/menubar-icons.png"))
        print("Wrote \(dir)/menubar-icons.png")
    }

    /// Draws a page of the panel to a PNG: from this Mac's real devices, or (with --demo) the made-up README data.
    @MainActor static func snapshot(to path: String, page: String, demo: Bool) {
        let model = demo ? Model.demo() : Model()
        model.staticLayout = true
        if !demo { model.refreshDevices(); spin(0.5); model.refresh() }
        switch page {
        case "output": model.page = .output(model.output?.uid ?? "")
        case "input": model.page = .input
        case "equalizer": model.page = .equalizer
        case "spatial": model.page = .spatial
        case "sound": model.page = .effects
        case "headphones": model.page = .headphones
        case "options": model.page = .options
        case "advanced": model.page = .advanced
        case "updates": model.page = .updates
        default: model.page = .main
        }
        let view = RootView(model: model)
            .background(RoundedRectangle(cornerRadius: 22).fill(Color(white: 0.17)))
            .environment(\.colorScheme, .dark)
        let renderer = ImageRenderer(content: view)
        renderer.scale = 2
        guard let image = renderer.nsImage, let tiff = image.tiffRepresentation,
              let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) else {
            print("render failed"); return
        }
        try? png.write(to: URL(fileURLWithPath: path))
        print("Wrote \(path) (\(Int(image.size.width))×\(Int(image.size.height)) pt)")
    }

    // MARK: Icon

    /// The app icon, drawn in code (no binary assets in the repo).
    static func writeIconset(to dir: String) {
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        for base in [16, 32, 128, 256, 512] {
            for scale in [1, 2] {
                let px = base * scale
                let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                                           samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                           colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
                NSGraphicsContext.saveGraphicsState()
                NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
                drawIcon(size: CGFloat(px))
                NSGraphicsContext.restoreGraphicsState()
                let name = scale == 1 ? "icon_\(base)x\(base).png" : "icon_\(base)x\(base)@2x.png"
                try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: dir + "/" + name))
            }
        }
    }

    static func iconImage(size: CGFloat) -> NSImage {
        NSImage(size: NSSize(width: size, height: size), flipped: false) { _ in
            drawIcon(size: size)
            return true
        }
    }

    /// A waveform of light on a deep glass tile: seven glowing bars whose colours run through the spectrum
    /// with faint sound rings spreading behind them.
    static func drawIcon(size s: CGFloat) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        let inset = s * 0.1
        let tileRect = CGRect(x: inset, y: inset, width: s - 2 * inset, height: s - 2 * inset)
        let radius = tileRect.width * 0.225
        let tile = CGPath(roundedRect: tileRect, cornerWidth: radius, cornerHeight: radius, transform: nil)
        let space = CGColorSpaceCreateDeviceRGB()
        func color(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor { CGColor(red: r, green: g, blue: b, alpha: a) }

        // Soft drop shadow under the tile.
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -s * 0.012), blur: s * 0.03, color: color(0, 0, 0, 0.35))
        ctx.addPath(tile); ctx.setFillColor(color(0.03, 0.05, 0.10)); ctx.fillPath()
        ctx.restoreGState()

        ctx.saveGState()
        ctx.addPath(tile); ctx.clip()
        // Tile: deep blue-black, lighter at the top.
        let bg = CGGradient(colorsSpace: space, colors: [color(0.10, 0.13, 0.27), color(0.02, 0.03, 0.08)] as CFArray, locations: [0, 1])!
        ctx.drawLinearGradient(bg, start: CGPoint(x: s / 2, y: tileRect.maxY), end: CGPoint(x: s / 2, y: tileRect.minY), options: [])

        let center = CGPoint(x: s / 2, y: s / 2)
        // A low glow behind the bars.
        let halo = CGGradient(colorsSpace: space, colors: [color(0.45, 0.55, 1, 0.34), color(0.55, 0.35, 1, 0.10), color(0.2, 0.2, 0.6, 0)] as CFArray,
                              locations: [0, 0.5, 1])!
        ctx.drawRadialGradient(halo, startCenter: center, startRadius: 0, endCenter: center, endRadius: s * 0.44, options: [])

        // Sound rings, spreading out and fading.
        for (i, r) in [0.27, 0.345, 0.42].enumerated() {
            ctx.addEllipse(in: CGRect(x: center.x - s * r, y: center.y - s * r, width: s * r * 2, height: s * r * 2))
            ctx.setStrokeColor(color(0.75, 0.82, 1, 0.13 - CGFloat(i) * 0.035))
            ctx.setLineWidth(max(1, s * 0.006))
            ctx.strokePath()
        }

        // Seven bars: a waveform at its loudest in the middle, each bar a step through the spectrum.
        let heights: [CGFloat] = [0.20, 0.36, 0.55, 0.70, 0.55, 0.36, 0.20]
        let hues: [CGFloat] = [0.93, 0.83, 0.74, 0.63, 0.54, 0.48, 0.42]
        let barWidth = s * 0.062, gap = s * 0.034
        let total = CGFloat(heights.count) * barWidth + CGFloat(heights.count - 1) * gap
        for (i, h) in heights.enumerated() {
            let x = center.x - total / 2 + CGFloat(i) * (barWidth + gap)
            let height = s * h * 0.62
            let rect = CGRect(x: x, y: center.y - height / 2, width: barWidth, height: height)
            let bar = CGPath(roundedRect: rect, cornerWidth: barWidth / 2, cornerHeight: barWidth / 2, transform: nil)
            let top = NSColor(hue: hues[i], saturation: 0.55, brightness: 1, alpha: 1).cgColor
            let bottom = NSColor(hue: hues[i], saturation: 0.85, brightness: 0.95, alpha: 1).cgColor
            ctx.saveGState()
            ctx.setShadow(offset: .zero, blur: s * 0.035, color: bottom.copy(alpha: 0.85))
            ctx.addPath(bar); ctx.setFillColor(bottom); ctx.fillPath()
            ctx.restoreGState()
            ctx.saveGState()
            ctx.addPath(bar); ctx.clip()
            let g = CGGradient(colorsSpace: space, colors: [color(1, 1, 1, 0.95), top, bottom] as CFArray, locations: [0, 0.35, 1])!
            ctx.drawLinearGradient(g, start: CGPoint(x: rect.midX, y: rect.maxY), end: CGPoint(x: rect.midX, y: rect.minY), options: [])
            ctx.restoreGState()
        }

        // Glass: a gentle highlight across the top half and a hairline rim.
        let gloss = CGGradient(colorsSpace: space, colors: [color(1, 1, 1, 0.15), color(1, 1, 1, 0)] as CFArray, locations: [0, 1])!
        ctx.drawLinearGradient(gloss, start: CGPoint(x: 0, y: tileRect.maxY), end: CGPoint(x: 0, y: tileRect.midY), options: [])
        ctx.restoreGState()
        ctx.addPath(tile)
        ctx.setStrokeColor(color(1, 1, 1, 0.14)); ctx.setLineWidth(max(1, s * 0.004)); ctx.strokePath()
    }
}
