import AppKit
import CoreAudio
import SwiftUI

// README and social images, rendered from the real panel views with made-up demo data
// (`Timbre --marketing <folder>`). Demo mode never reads or changes anything on the Mac.

extension Model {
    static func demo() -> Model {
        let m = Model()
        m.isDemo = true
        m.staticLayout = true
        m.settings = .defaults
        m.sound = SoundSettings()
        m.softwareVolumes = [:]
        m.ignoredUpdate = nil
        m.currentVersion = Version("2.0.0")!
        func dev(_ id: AudioObjectID, _ uid: String, _ name: String, _ transport: UInt32, out: Int, input: Int, _ kind: AudioDevice.Kind) -> AudioDevice {
            AudioDevice(id: id, uid: uid, name: name, transport: transport, outputChannels: out, inputChannels: input, isAggregate: false, kind: kind)
        }
        let speakers = dev(90_001, "demo-speakers", "MacBook Pro Speakers", kAudioDeviceTransportTypeBuiltIn, out: 2, input: 0, .builtInSpeakers)
        let airpods = dev(90_002, "0A-1B-2C-3D-4E-5F:output", "AirPods Pro", kAudioDeviceTransportTypeBluetooth, out: 2, input: 1, .airPodsPro)
        let monitor = dev(90_003, "demo-monitor", "Horizon 27 4K", kAudioDeviceTransportTypeDisplayPort, out: 2, input: 0, .display)
        let homepod = dev(90_004, "demo-airplay", "Living Room", kAudioDeviceTransportTypeAirPlay, out: 2, input: 0, .airPlay)
        let mic = dev(90_005, "demo-mic", "MacBook Pro Microphone", kAudioDeviceTransportTypeBuiltIn, out: 0, input: 1, .builtInMic)
        let podsMic = dev(90_006, "0A-1B-2C-3D-4E-5F:input", "AirPods Pro", kAudioDeviceTransportTypeBluetooth, out: 0, input: 1, .airPodsPro)
        m.outputs = [speakers, airpods, monitor, homepod]
        m.inputs = [mic, podsMic]
        m.output = airpods
        m.input = mic
        m.volume = 0.62
        m.inputVolume = 0.7
        m.headphones = HeadphoneInfo(address: "0a1b2c3d4e5f", name: "AirPods Pro", productID: 0x2024, model: HeadphoneModel.known[0x2024],
                                     batteryLeft: 82, batteryRight: 79, batteryCase: 64, batterySingle: nil,
                                     listeningMode: .adaptive, modes: [.off, .transparency, .adaptive, .noiseCancellation], earDetection: true)
        m.headTrackingAvailable = true
        m.sampleRate = 48_000
        m.sampleRates = [44_100, 48_000]
        m.bitDepth = 24
        m.deviceLatency = 9.8
        m.engineState = .running
        m.engineLatency = 10.7
        m.accessibilityTrusted = true
        // Nothing from this Mac: no real apps, rankings or muting.
        m.priorities = Priorities()
        m.appVolumes = [:]
        m.appMuted = []
        m.micsMuted = false
        m.unmutableMics = []
        m.apps = [AudioApp(id: "com.apple.Music", name: "Music", pid: 0, objects: [], isPlaying: true),
                  AudioApp(id: "com.apple.Safari", name: "Safari", pid: 0, objects: [], isPlaying: true)]
        m.appVolumes = ["com.apple.Safari": 0.45]
        return m
    }
}

// MARK: - Scene pieces

/// An original abstract wallpaper: soft colour fields across a deep night sky, like sound made visible.
/// Drawn pixel by pixel with a little dither, because SwiftUI's own gradients and blurs come out banded in
/// ImageRenderer on recent macOS versions.
struct Wallpaper: View {
    var variant = 0

    var body: some View {
        GeometryReader { g in
            Image(decorative: WallpaperPainter.image(variant: variant, size: g.size), scale: WallpaperPainter.scale)
                .resizable()
                .frame(width: g.size.width, height: g.size.height)
        }
    }
}

enum WallpaperPainter {
    static let scale: CGFloat = 2
    private static var cache: [String: CGImage] = [:]

    /// (r, g, b) colour fields per variant: centre x, centre y, radius x, radius y (fractions of the canvas), strength.
    private typealias Field = (r: Double, g: Double, b: Double, x: Double, y: Double, rx: Double, ry: Double, a: Double)
    private static let palettes: [[Field]] = [
        [(0.20, 0.35, 1.00, 0.15, 0.30, 0.55, 0.60, 0.85), (0.85, 0.25, 0.80, 0.55, 0.85, 0.45, 0.50, 0.75),
         (0.10, 0.75, 0.90, 0.98, 0.98, 0.35, 0.45, 0.70), (0.50, 0.25, 1.00, 0.92, 0.10, 0.40, 0.45, 0.65)],
        [(0.05, 0.70, 0.85, 0.15, 0.25, 0.55, 0.60, 0.80), (0.35, 0.30, 1.00, 0.55, 0.85, 0.45, 0.50, 0.75),
         (0.10, 0.85, 0.60, 0.98, 0.95, 0.35, 0.45, 0.65), (0.80, 0.30, 0.90, 0.92, 0.10, 0.40, 0.45, 0.65)],
        [(0.90, 0.30, 0.55, 0.15, 0.30, 0.55, 0.60, 0.80), (0.45, 0.25, 0.95, 0.55, 0.85, 0.45, 0.50, 0.75),
         (1.00, 0.55, 0.35, 0.98, 0.98, 0.35, 0.45, 0.65), (0.20, 0.50, 1.00, 0.92, 0.10, 0.40, 0.45, 0.65)],
        [(0.25, 0.55, 1.00, 0.15, 0.30, 0.55, 0.60, 0.80), (0.10, 0.80, 0.75, 0.55, 0.85, 0.45, 0.50, 0.75),
         (0.65, 0.30, 1.00, 0.98, 0.98, 0.35, 0.45, 0.65), (0.95, 0.40, 0.70, 0.92, 0.10, 0.40, 0.45, 0.65)],
    ]

    static func image(variant: Int, size: CGSize) -> CGImage {
        let w = max(1, Int(size.width * scale)), h = max(1, Int(size.height * scale))
        let key = "\(variant)-\(w)x\(h)"
        if let cached = cache[key] { return cached }
        let fields = palettes[variant % palettes.count]
        var bytes = [UInt8](repeating: 255, count: w * h * 4)
        var seed: UInt32 = 0x9E37_79B9
        for y in 0..<h {
            let fy = Double(y) / Double(h)
            for x in 0..<w {
                let fx = Double(x) / Double(w)
                // Night sky: a little lighter at the top.
                var r = 0.03 + 0.03 * fy, g = 0.04 + 0.01 * fy, b = 0.10 + 0.06 * fy
                for f in fields {
                    let dx = (fx - f.x) / f.rx, dy = (fy - f.y) / f.ry
                    let a = f.a * exp(-(dx * dx + dy * dy) * 2.2)
                    r += (f.r - r) * a; g += (f.g - g) * a; b += (f.b - b) * a
                }
                // A faint diagonal beam of light.
                let beam = max(0, 1 - abs((fx - 0.25 - fy * 0.35) / 0.18)) * 0.05
                r += beam; g += beam; b += beam
                // Triangular dither of about one step, so 8-bit output has no bands.
                seed = seed &* 1_664_525 &+ 1_013_904_223
                let n1 = Double(seed >> 16 & 0xFF) / 255
                seed = seed &* 1_664_525 &+ 1_013_904_223
                let n2 = Double(seed >> 16 & 0xFF) / 255
                let d = (n1 + n2 - 1) / 255
                let i = (y * w + x) * 4
                bytes[i] = UInt8(min(max((r + d) * 255, 0), 255))
                bytes[i + 1] = UInt8(min(max((g + d) * 255, 0), 255))
                bytes[i + 2] = UInt8(min(max((b + d) * 255, 0), 255))
            }
        }
        let provider = CGDataProvider(data: Data(bytes) as CFData)!
        let image = CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                            provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)!
        cache[key] = image
        return image
    }
}

/// A Liquid Glass–style panel: the wallpaper behind it, blurred and tinted, with a bright rim.
/// It measures where it sits on the canvas, so the blurred backdrop lines up with the wallpaper.
struct GlassPanel<Content: View>: View {
    let canvas: CGSize
    var variant = 0
    var radius: CGFloat = 22
    @ViewBuilder var content: () -> Content

    var body: some View {
        content()
            .background(alignment: .topLeading) {
                GeometryReader { g in
                    let f = g.frame(in: .named("canvas"))
                    Wallpaper(variant: variant)
                        .frame(width: canvas.width, height: canvas.height)
                        .blur(radius: 24)
                        .offset(x: -f.minX, y: -f.minY)
                }
                .overlay(Color(red: 0.08, green: 0.08, blue: 0.12).opacity(0.55))
            }
            .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(LinearGradient(colors: [.white.opacity(0.38), .white.opacity(0.08), .white.opacity(0.16)],
                                                 startPoint: .top, endPoint: .bottom), lineWidth: 1)
            )
            .shadow(color: .black.opacity(0.45), radius: 34, y: 18)
    }
}

/// The right end of a macOS menu bar, with Timbre's item highlighted.
struct MenuBarStrip: View {
    var itemX: CGFloat
    var width: CGFloat
    var body: some View {
        ZStack(alignment: .topLeading) {
            LinearGradient(colors: [.black.opacity(0.28), .black.opacity(0)], startPoint: .top, endPoint: .bottom)
                .frame(width: width, height: 40)
            HStack(spacing: 18) {
                ZStack {
                    Capsule().fill(Color.white.opacity(0.22)).frame(width: 36, height: 22)
                    Image(systemName: "waveform").font(.system(size: 14, weight: .semibold))
                }
                Image(systemName: "battery.75percent").font(.system(size: 15))
                Image(systemName: "wifi").font(.system(size: 13, weight: .semibold))
                Image(systemName: "magnifyingglass").font(.system(size: 13, weight: .semibold))
                Image(systemName: "switch.2").font(.system(size: 13, weight: .semibold))
                Text("Thu 10 Dec  9:41").font(.system(size: 13, weight: .semibold))
            }
            .foregroundStyle(.white)
            .frame(height: 30)
            .offset(x: itemX - 18)
        }
    }
}

/// The panel's content area, as in the app (320 pt wide, 10 pt vertical padding).
struct PanelBody<Content: View>: View {
    @ViewBuilder var content: () -> Content
    var body: some View {
        content().padding(.vertical, 10).frame(width: 320, alignment: .topLeading).fixedSize(horizontal: false, vertical: true)
    }
}

struct Headline: View {
    let eyebrow: String
    let title: String
    let text: String
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(eyebrow.uppercased()).font(.system(size: 13, weight: .bold)).tracking(2)
                .foregroundStyle(LinearGradient(colors: [Color(red: 0.55, green: 0.75, blue: 1), Color(red: 0.95, green: 0.6, blue: 1)],
                                                startPoint: .leading, endPoint: .trailing))
            Text(title).font(.system(size: 46, weight: .bold)).tracking(-1).foregroundStyle(.white)
                .fixedSize(horizontal: false, vertical: true)
            Text(text).font(.system(size: 18.5, weight: .regular)).foregroundStyle(.white.opacity(0.8))
                .lineSpacing(4).fixedSize(horizontal: false, vertical: true)
        }
    }
}

// MARK: - Scenes

enum Marketing {
    static let size = CGSize(width: 1000, height: 640)

    /// Text on the left, the panel on the right, both centred vertically.
    @MainActor
    static func feature<P: View>(variant: Int, eyebrow: String, title: String, text: String,
                                 @ViewBuilder panel: () -> P) -> some View {
        let content = panel()
        return ZStack {
            Wallpaper(variant: variant)
            HStack(alignment: .center, spacing: 0) {
                Headline(eyebrow: eyebrow, title: title, text: text).frame(width: 470, alignment: .leading)
                Spacer(minLength: 40)
                GlassPanel(canvas: size, variant: variant) { PanelBody { content } }
            }
            .padding(.horizontal, 66)
        }
    }

    @MainActor
    static func render(to dir: String) {
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)

        // Hero: the icon and name on the left, the panel dropping from the menu bar on the right.
        let hero = Model.demo()
        hero.sound.eqOn = true
        hero.sound.eqGains = EQ.presets.first { $0.name == "Acoustic" }!.gains
        hero.sound.spatial = .headTracked
        hero.settings.showMicrophone = false
        save(ZStack(alignment: .topLeading) {
            Wallpaper(variant: 0)
            MenuBarStrip(itemX: 670, width: size.width)
            GlassPanel(canvas: size) { PanelBody { MainPage(model: hero) } }
                .scaleEffect(0.86, anchor: .top)
                .offset(x: 530, y: 38)
            VStack(alignment: .leading, spacing: 18) {
                Image(nsImage: DevTools.iconImage(size: 300)).resizable().frame(width: 104, height: 104)
                    .shadow(color: .black.opacity(0.4), radius: 14, y: 8)
                Text("Timbre").font(.system(size: 84, weight: .bold)).tracking(-2.5).foregroundStyle(.white)
                Text("Every sound setting\non your Mac, one click away.")
                    .font(.system(size: 27, weight: .medium)).foregroundStyle(.white.opacity(0.84)).lineSpacing(4)
            }
            .offset(x: 70, y: 150)
        }, size: size, to: dir + "/hero.png")

        let spatial = Model.demo()
        spatial.sound.spatial = .headTracked
        spatial.sound.room = .medium
        spatial.page = .spatial
        save(feature(variant: 1, eyebrow: "Spatial Audio · Beta", title: "Speakers around you.\nAny headphones.",
                     text: "Timbre renders stereo with Apple's own spatial audio engine, the one behind spatial audio on AirPods, so the sound comes from in front of you instead of inside your head. With AirPods it follows your head. On a Mac's speakers it widens the sound past the edges of the screen.") {
            SpatialPage(model: spatial)
        }, size: size, to: dir + "/spatial.png")

        let eq = Model.demo()
        eq.sound.eqOn = true
        eq.sound.eqGains = [4, 3.5, 2, 0.5, -1, -1, 0.5, 2, 3, 3.5]
        save(feature(variant: 2, eyebrow: "Equalizer", title: "Ten bands.\nFifteen presets.",
                     text: "Shape the sound from 32 Hz to 16 kHz, or start from a preset. The curve you see is drawn from the same filters that run on your sound, and Timbre leaves headroom so boosts don't distort.") {
            EqualizerPage(model: eq)
        }, size: size, to: dir + "/equalizer.png")

        let pods = Model.demo()
        save(feature(variant: 3, eyebrow: "AirPods and Beats", title: "Battery and\nnoise control.",
                     text: "See each AirPod and the case at a glance, and switch between Noise Cancellation, Adaptive, Transparency and Off right from the menu bar. Timbre only shows the modes your pair actually has.") {
            HeadphonesPage(model: pods)
        }, size: size, to: dir + "/airpods.png")

        let group = Model.demo()
        let mo = AudioDevice(id: 90_010, uid: MultiOutput.uid, name: MultiOutput.name, transport: kAudioDeviceTransportTypeAggregate,
                             outputChannels: 2, inputChannels: 0, isAggregate: true, kind: .multiOutput)
        group.outputs.append(mo)
        group.output = mo
        group.group = ["0A-1B-2C-3D-4E-5F:output", "demo-monitor"]
        group.memberVolumes = ["0A-1B-2C-3D-4E-5F:output": 0.55, "demo-monitor": 0.8]
        group.volume = 0.8
        group.settings.showHeadphones = false
        group.settings.showSoundControls = false
        group.settings.showMicrophone = false
        save(feature(variant: 0, eyebrow: "Outputs and inputs", title: "Switch in one click.\nOr play everywhere.",
                     text: "Pick any speaker, headphones or display, or tick several to play to all of them at once, each with its own volume. HDMI and DisplayPort speakers get a working volume slider and volume keys too.") {
            MainPage(model: group)
        }, size: size, to: dir + "/outputs.png")

        let fx = Model.demo()
        fx.sound.bassBoost = 4
        fx.sound.clarity = true
        fx.sound.nightMode = true
        save(feature(variant: 1, eyebrow: "Sound effects", title: "Made for\nyour ears.",
                     text: "Bass Boost, Vocal Clarity, Night Mode, Crossfeed, Mono Audio, Balance and Volume Boost, all running on your Mac as you listen. With everything off, Timbre doesn't touch your sound at all.") {
            SoundPage(model: fx)
        }, size: size, to: dir + "/effects.png")

        let keys = Model.demo()
        keys.settings.shortcut = .ctrlOptS
        let bar = HUDLevel()
        bar.level = 0.6875
        save(ZStack(alignment: .topLeading) {
            Wallpaper(variant: 2)
            MenuBarStrip(itemX: 670, width: size.width)
            GlassPanel(canvas: size, variant: 2, radius: VolumeHUDView.size.height / 2) { VolumeHUDView(state: bar) }
                .offset(x: 66, y: 112)
            Headline(eyebrow: "Volume keys", title: "Volume for\nevery speaker.",
                     text: "macOS can't change the volume of a monitor's or TV's speakers. Timbre can: the volume keys work again, with a bar in macOS's style. Timbre receives only the volume keys, never what you type.")
                .frame(width: 470, alignment: .leading)
                .offset(x: 66, y: 216)
            GlassPanel(canvas: size, variant: 2) {
                PanelBody {
                    VStack(alignment: .leading, spacing: 0) {
                        DetailHeader(title: "Advanced Settings") {}
                        KeySettings(model: keys)
                    }
                }
            }
            .offset(x: size.width - 66 - 320, y: 90)
        }, size: size, to: dir + "/keys.png")

        let upd = Model.demo()
        upd.settings.showHeadphones = false
        upd.settings.showMicrophone = false
        upd.settings.showApps = false
        upd.releases = demoReleases(including: "2.1.0")
        save(feature(variant: 3, eyebrow: "Updates", title: "A new version?\nIgnore or Install.",
                     text: "A small box at the top of the panel says when a new version is out. Install it in one click, or let Timbre update itself while you're away. Every download must be signed with Timbre's release key before it's installed.") {
            MainPage(model: upd)
        }, size: size, to: dir + "/updates.png")

        let pod = Model.demo()
        pod.sound.spatial = .headTracked
        pod.previewPodOpen = true
        pod.settings.showMicrophone = false
        pod.settings.showApps = false
        pod.settings.showHeadphones = false
        save(feature(variant: 2, eyebrow: "Spatial Audio and Boost", title: "Point. Pick.\nHold. Drag.",
                     text: "Point at Spatial Audio and it opens into Fixed and Head Tracked; move away and it closes on your choice. Press and hold Boost, then drag to set it from +1 to +12 dB, with a click in the trackpad at every step.") {
            MainPage(model: pod)
        }, size: size, to: dir + "/controls.png")

        // Boost's level meter, for checking by eye (not a README image).
        if ProcessInfo.processInfo.environment["TIMBRE_RENDER_CHECKS"] != nil {
            let boost = Model.demo()
            boost.sound.volumeBoost = 7
            boost.previewBoostMeter = true
            boost.settings.showHeadphones = false
            boost.settings.showApps = false
            save(feature(variant: 2, eyebrow: "Check", title: "Boost meter", text: "") { MainPage(model: boost) }, size: size, to: dir + "/check-boost.png")
        }

        let apps = Model.demo()
        apps.apps += [AudioApp(id: "com.apple.FaceTime", name: "FaceTime", pid: 0, objects: [], isPlaying: true),
                      AudioApp(id: "com.apple.podcasts", name: "Podcasts", pid: 0, objects: [], isPlaying: false),
                      AudioApp(id: "com.apple.TV", name: "TV", pid: 0, objects: [], isPlaying: false)]
        apps.appVolumes = ["com.apple.Safari": 0.45, "com.apple.Music": 0.8]
        apps.appMuted = ["com.apple.podcasts"]
        apps.page = .apps
        save(feature(variant: 3, eyebrow: "Apps", title: "A volume for\nevery app.",
                     text: "Turn the browser down under your music, or mute one app and leave the rest. Each app keeps its volume, even after it quits. Built on macOS's own audio taps: no driver, nothing to install.") {
            AppsPage(model: apps)
        }, size: size, to: dir + "/apps.png")

        let mics = Model.demo()
        let usb = AudioDevice(id: 90_007, uid: "demo-usb-mic", name: "USB Microphone", transport: kAudioDeviceTransportTypeUSB,
                              outputChannels: 0, inputChannels: 1, isAggregate: false, kind: .other)
        mics.inputs.insert(usb, at: 0)
        mics.input = usb
        var order = PriorityList()
        order.automatic = true
        order.learn([usb] + mics.inputs.filter { $0.uid != usb.uid })
        mics.priorities.inputs = order
        mics.page = .input
        mics.settings.micShortcut = .ctrlOptM
        save(feature(variant: 0, eyebrow: "Priority", title: "AirPods for sound.\nYour mic for calls.",
                     text: "Rank your microphones and outputs. When a device connects or leaves, Timbre switches to the highest one there, so AirPods can play while your desk mic does the talking. Mute every mic at once with one shortcut.") {
            VStack(alignment: .leading, spacing: 0) {
                DetailHeader(title: "Microphone") {}
                SectionTitle(text: "Priority")
                PriorityEditor(model: mics, input: true)
                PanelDivider().padding(.top, 4)
                SettingSwitch(title: "Mute every microphone", subtitle: "Or press ⌃⌥M in any app", isOn: false) { _ in }
            }
        }, size: size, to: dir + "/priority.png")

        let pro = Model.demo()
        pro.page = .proDevice("demo-speakers", input: false)
        save(feature(variant: 1, eyebrow: "Sound Pro", title: "Audio MIDI Setup,\nwithout the hunt.",
                     text: "Sample rate, bit depth, each channel's volume, left and right swapped, latency, the clock, which output plays alerts. Combine microphones into one input to record them on separate tracks.") {
            ProDevicePage(model: pro, uid: "demo-speakers", input: false)
        }, size: size, to: dir + "/pro.png")

        renderLooks(to: dir)

        // Social preview (GitHub's recommended 1280 × 640).
        let social = CGSize(width: 1280, height: 640)
        let soc = Model.demo()
        soc.sound.eqOn = true
        soc.sound.eqGains = EQ.presets.first { $0.name == "Acoustic" }!.gains
        soc.sound.spatial = .headTracked
        soc.settings.showMicrophone = false
        save(ZStack(alignment: .topLeading) {
            Wallpaper(variant: 0)
            HStack(spacing: 28) {
                Image(nsImage: DevTools.iconImage(size: 300)).resizable().frame(width: 132, height: 132)
                    .shadow(color: .black.opacity(0.4), radius: 14, y: 8)
                VStack(alignment: .leading, spacing: 6) {
                    Text("Timbre").font(.system(size: 100, weight: .bold)).tracking(-3).foregroundStyle(.white)
                    Text("Every sound setting on your Mac,\none click away.")
                        .font(.system(size: 30, weight: .medium)).foregroundStyle(.white.opacity(0.84))
                }
            }
            .offset(x: 80, y: 200)
            GlassPanel(canvas: social) { PanelBody { MainPage(model: soc) } }
                .scaleEffect(0.8, anchor: .top)
                .offset(x: 900, y: 40)
        }, size: social, scale: 1, to: dir + "/social.png")

        if let tiff = DevTools.iconImage(size: 512).tiffRepresentation,
           let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
            try? png.write(to: URL(fileURLWithPath: dir + "/icon.png"))
        }
    }

    /// Looks: all seven panel looks side by side, and every volume bar look.
    @MainActor
    static func renderLooks(to dir: String) {
        let styles = PanelStyle.allCases.filter { $0 != .automatic }
        let short: [PanelStyle: String] = [.macintosh: "1984", .platinum: "Mac OS 8 and 9", .aqua: "10.0 to 10.4",
                                           .leopard: "10.5 to 10.9", .yosemite: "10.10 to 10.15", .bigSur: "macOS 11 to 15",
                                           .glass: "macOS 26 on"]
        let models = styles.map { style -> Model in
            let m = Model.demo()
            m.sound.eqOn = true
            m.sound.eqGains = EQ.presets.first { $0.name == "Acoustic" }!.gains
            m.sound.spatial = .headTracked
            m.settings.showMicrophone = false
            m.settings.choosePanel(style)
            return m
        }
        // Each panel at its own natural height, measured once.
        let heights = models.map { m -> CGFloat in
            let r = ImageRenderer(content: RootView(model: m).frame(width: 320).fixedSize(horizontal: false, vertical: true))
            return r.cgImage.map { CGFloat($0.height) } ?? 600
        }
        let scale: CGFloat = 0.385, gap: CGFloat = 12
        let tileWidth = 320 * scale
        let rowWidth = CGFloat(styles.count) * tileWidth + CGFloat(styles.count - 1) * gap
        let top: CGFloat = 278
        save(ZStack(alignment: .topLeading) {
            Wallpaper(variant: 3)
            VStack(spacing: 12) {
                Text("LOOKS").font(.system(size: 13, weight: .bold)).tracking(2)
                    .foregroundStyle(LinearGradient(colors: [Color(red: 0.55, green: 0.75, blue: 1), Color(red: 0.95, green: 0.6, blue: 1)],
                                                    startPoint: .leading, endPoint: .trailing))
                Text("Every Mac since 1984.").font(.system(size: 46, weight: .bold)).tracking(-1).foregroundStyle(.white)
                Text("Dress Timbre's panel and its volume bar as the first Macintosh, Mac OS 8 and 9, Aqua, Leopard, Yosemite, Big Sur or Liquid Glass. Automatic follows your macOS.")
                    .font(.system(size: 18.5)).foregroundStyle(.white.opacity(0.8)).lineSpacing(4)
                    .multilineTextAlignment(.center).frame(width: 760)
            }
            .frame(width: size.width).offset(y: 110)
            ForEach(Array(styles.enumerated()), id: \.offset) { i, style in
                let x = (size.width - rowWidth) / 2 + CGFloat(i) * (tileWidth + gap)
                LookTile(style: style, model: models[i], scale: scale, height: heights[i], canvas: size, variant: 3)
                    .offset(x: x, y: top)
                VStack(spacing: 2) {
                    Text(style.name).font(.system(size: 13.5, weight: .semibold)).foregroundStyle(.white)
                    Text(short[style] ?? "").font(.system(size: 11.5)).foregroundStyle(.white.opacity(0.7))
                }
                .frame(width: tileWidth + gap)
                .offset(x: x - gap / 2, y: top + (heights.max() ?? 600) * scale + 10)
            }
        }, size: size, to: dir + "/looks.png")

        // The volume bars: the two squares on top, the four bars below, each named.
        let state = HUDLevel()
        state.level = 10.5 / 16
        state.device = "AirPods Pro"
        let x0 = size.width - 66 - 424
        func caption(_ text: String) -> some View {
            Text(text).font(.system(size: 13.5, weight: .semibold)).foregroundStyle(.white.opacity(0.9))
        }
        let rows: [(BarStyle, String)] = [(.macintosh, "Macintosh"), (.platinum, "Platinum"), (.tahoe, "Tahoe"), (.segmented, "macOS 27")]
        save(ZStack(alignment: .topLeading) {
            Wallpaper(variant: 0)
            Headline(eyebrow: "Volume bar looks", title: "The bar gets\na look, too.",
                     text: "Aqua's dark square, the frosted square of OS X 10.10 to macOS 15, and the bars of macOS 26 and 27. The first Macintosh and Mac OS 8 and 9 had none on screen, so theirs are new, drawn in the style of their day. Pick one, or let it follow the panel.")
                .frame(width: 400, alignment: .leading)
                .offset(x: 66, y: 140)
            BarTile(style: .aqua, state: state, canvas: size, variant: 0).offset(x: x0, y: 42)
            caption("Aqua").frame(width: 200).offset(x: x0, y: 250)
            BarTile(style: .yosemite, state: state, canvas: size, variant: 0).offset(x: x0 + 224, y: 42)
            caption("Yosemite").frame(width: 200).offset(x: x0 + 224, y: 250)
            ForEach(Array(rows.enumerated()), id: \.offset) { i, row in
                let y = 298 + CGFloat(i) * 78
                BarTile(style: row.0, state: state, canvas: size, variant: 0).offset(x: x0, y: y)
                caption(row.1).frame(height: row.0.size.height).offset(x: x0 + 312, y: y)
            }
        }, size: size, to: dir + "/bars.png")
    }

    /// The real release, plus an example future one for the update box.
    private static func demoReleases(including future: String?) -> [Release] {
        let f = ISO8601DateFormatter()
        let base = "https://github.com/Ranbo-codez/Timbre/releases/download"
        func r(_ v: String, _ date: String, _ notes: String) -> Release {
            Release(version: Version(v)!, title: "Timbre \(v)", notes: notes, published: f.date(from: date), page: nil,
                    dmg: .init(url: URL(string: "\(base)/v\(v)/Timbre.dmg")!, size: 0, digest: nil),
                    signature: .init(url: URL(string: "\(base)/v\(v)/Timbre.dmg.sig")!, size: 0, digest: nil))
        }
        var list = [r("2.0.0", "2026-12-11T12:00:00Z", "- A volume for every app\n- Priority for outputs and microphones\n- Sound Pro\n- Looks from every Mac since 1984"),
                    r("1.0.0", "2026-12-10T18:00:00Z", "- First release")]
        if let future { list.insert(r(future, "2027-01-15T10:00:00Z", "- An example of a future release"), at: 0) }
        return list
    }

    @MainActor
    private static func save<V: View>(_ view: V, size: CGSize, scale: CGFloat = 2, to path: String) {
        let content = view
            .frame(width: size.width, height: size.height, alignment: .topLeading)
            .coordinateSpace(name: "canvas")
            .clipped()
            .environment(\.colorScheme, .dark)
            .tint(Color(red: 0.04, green: 0.52, blue: 1))
        let renderer = ImageRenderer(content: content)
        renderer.scale = scale
        guard let rendered = renderer.cgImage else { print("render failed: \(path)"); return }
        // ImageRenderer gives 16 bits per channel on recent macOS; README images only need 8 (a third of the size).
        let w = rendered.width, h = rendered.height
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
        ctx.draw(rendered, in: CGRect(x: 0, y: 0, width: w, height: h))
        guard let image = ctx.makeImage() else { return }
        let rep = NSBitmapImageRep(cgImage: image)
        guard let png = rep.representation(using: .png, properties: [:]) else { return }
        try? png.write(to: URL(fileURLWithPath: path))
        print("Wrote \(path) (\(image.width)×\(image.height), \(png.count / 1024) KB)")
    }
}
