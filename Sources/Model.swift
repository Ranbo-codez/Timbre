import AppKit
import CoreAudio
import ServiceManagement
import SwiftUI

enum Page: Equatable {
    case main, outputs, apps, pro, proDevice(String, input: Bool), combine, output(String), input, equalizer, spatial, effects, headphones, options, advanced, updates, panelLook, barLook
}

/// Everything the panel shows. Reads come from the system; writes go straight back to it.
final class Model: ObservableObject {
    @Published var page: Page = .main

    // Devices
    @Published var outputs: [AudioDevice] = []
    @Published var inputs: [AudioDevice] = []
    /// The output apps play to (may be Timbre's multi-output device).
    @Published var output: AudioDevice?
    @Published var input: AudioDevice?
    /// The outputs playing together, when several are.
    @Published var group: [String] = []
    @Published var volume: Double = 0.5
    @Published var muted = false
    /// The output has a volume of its own. If not, Timbre sets the volume itself, in its engine.
    @Published var hardwareVolume = true
    @Published var memberVolumes: [String: Double] = [:]
    @Published var inputVolume: Double = 0.5
    @Published var inputMuted = false
    @Published var inputHasVolume = true
    /// Your order of preference for outputs and microphones, and whether Timbre switches by it.
    @Published var priorities = Priorities.load() {
        didSet { if !isDemo && priorities != oldValue { priorities.save() } }
    }
    var autoSwitch = AutoSwitchClock()

    // The output's format, for its page
    @Published var sampleRate: Double = 0
    @Published var sampleRates: [Double] = []
    @Published var bitDepth: Int?
    @Published var deviceLatency: Double?

    // Headphones
    @Published var headphones: HeadphoneInfo?
    @Published var headTrackingAvailable = false
    @Published var headphoneBusy: ListeningMode?
    @Published var headphoneMessage: String?

    // Sound
    @Published var sound = SoundStore.load()
    @Published var engineState: Engine.State = .off
    @Published var engineLatency: Double?
    @Published var spatialPersonalized = false
    /// Volume for outputs macOS can't set (HDMI, DisplayPort), by device UID; 1 when absent.
    @Published var softwareVolumes: [String: Double] = (UserDefaults.standard.dictionary(forKey: "softwareVolumes") as? [String: Double]) ?? [:] {
        didSet { if !isDemo { UserDefaults.standard.set(softwareVolumes, forKey: "softwareVolumes") } }
    }
    @Published var softwareMuted: Set<String> = []

    // Apps
    /// Apps that use sound right now.
    @Published var apps: [AudioApp] = []
    /// Each app's own volume, by bundle ID; 1 (full) when absent.
    @Published var appVolumes: [String: Double] = (UserDefaults.standard.dictionary(forKey: "appVolumes") as? [String: Double]) ?? [:] {
        didSet { if !isDemo && appVolumes != oldValue { UserDefaults.standard.set(appVolumes, forKey: "appVolumes") } }
    }
    @Published var appMuted: Set<String> = Set(UserDefaults.standard.stringArray(forKey: "appMuted") ?? []) {
        didSet { if !isDemo && appMuted != oldValue { UserDefaults.standard.set(appMuted.sorted(), forKey: "appMuted") } }
    }

    /// Every microphone muted with the shortcut (or the button). Kept across restarts.
    @Published var micsMuted = UserDefaults.standard.bool(forKey: "micsMuted") {
        didSet { if !isDemo && micsMuted != oldValue { UserDefaults.standard.set(micsMuted, forKey: "micsMuted") } }
    }
    /// Microphones that have neither a mute switch nor a volume Timbre can turn down.
    @Published var unmutableMics: [String] = []
    /// The output whose sound is loaded, when each output keeps its own.
    private var soundOutputUID: String?

    /// Bumped after a Sound Pro change, so its pages read the devices again.
    @Published var proRevision = 0

    // App
    @Published var accessibilityTrusted = false
    @Published var launchAtLogin = false
    @Published var settings = TimbreSettings.current
    @Published var shortcutAvailable = true
    @Published var micShortcutAvailable = true
    @Published var keysWatching = false

    // Updates
    @Published var releases: [Release] = []
    @Published var updatePhase: Updater.Phase = .idle
    /// The release being downloaded or installed.
    @Published var updateWorking: Version?
    @Published var lastUpdateCheck: Date?
    @Published var ignoredUpdate: String? = UserDefaults.standard.string(forKey: "update.ignored") {
        didSet { if !isDemo { UserDefaults.standard.set(ignoredUpdate, forKey: "update.ignored") } }
    }
    var currentVersion = Version.current

    var onSettingsChange: ((TimbreSettings, TimbreSettings) -> Void)?
    /// The sound or the output changed: the engine needs to follow.
    var onSoundChange: (() -> Void)?
    /// Shows the volume bar where it's set to appear (after its position changes).
    var onPreviewHUD: (() -> Void)?
    /// Lays pages out without a scroll view, for ImageRenderer (README art and snapshots).
    var staticLayout = false
    /// The home page's height: every page uses it, so the panel keeps one size and longer pages scroll.
    @Published var homeHeight: CGFloat = 0
    /// How tall the panel may be on the screen it opens on; taller pages scroll.
    @Published var maxPanelHeight: CGFloat = 10_000
    /// Set for README/marketing renders: the model then holds made-up data and never touches the system.
    var isDemo = false
    /// README renders only: draw the Spatial Audio pod opened, or Boost's level meter, as if pointed at.
    var previewPodOpen = false
    var previewBoostMeter = false
    var onSizeChange: ((CGSize) -> Void)?

    private var lastVolumeWrite = Date.distantPast
    private var lastInputWrite = Date.distantPast
    private var lastHeadphoneRead = Date.distantPast

    // MARK: Reading

    var isGrouped: Bool { output?.isMultiOutput == true && group.count > 1 }
    /// What the output is called in the panel and the volume bar: its name, or the outputs playing together.
    var outputTitle: String {
        if isGrouped {
            let names = group.compactMap { device($0)?.name }
            return names.count == 2 ? "\(names[0]) + \(names[1])" : "\(names.count) Outputs"
        }
        return output?.name ?? "No Output"
    }
    /// The output in use is the AirPods or Beats shown in the headphones section.
    var outputIsHeadphones: Bool {
        guard let o = output, let h = headphones else { return false }
        return Headphones.address(fromAudioUID: o.uid) == h.address
    }
    /// Outputs you can pick (Timbre's own multi-output device is shown as the group, not as a row).
    var pickableOutputs: [AudioDevice] { outputs.filter { !$0.isMultiOutput } }
    func device(_ uid: String) -> AudioDevice? { outputs.first { $0.uid == uid } ?? inputs.first { $0.uid == uid } }

    /// Re-reads the devices and the defaults. Cheap enough to call on every change notification.
    func refreshDevices() {
        guard !isDemo else { return }
        let all = AudioSystem.devices()
        let outs = all.filter(\.hasOutput).sorted(by: Self.order)
        let ins = all.filter { $0.hasInput && !$0.isMultiOutput }.sorted(by: Self.order)
        setIfChanged(\.outputs, outs)
        setIfChanged(\.inputs, ins)
        let o = AudioSystem.device(AudioSystem.defaultDevice(input: false))
        let i = AudioSystem.device(AudioSystem.defaultDevice(input: true))
        setIfChanged(\.output, o)
        setIfChanged(\.input, i)
        setIfChanged(\.group, o?.isMultiOutput == true ? MultiOutput.members() : [])
        followOutputSound()
        var p = priorities
        p.outputs.learn(outs.filter { !$0.isMultiOutput })
        p.inputs.learn(ins)
        setIfChanged(\.priorities, p)
        refresh()
    }

    /// With "Remember for each output" on, switching output saves the old one's sound and loads the new one's.
    func followOutputSound() {
        guard settings.soundPerOutput, let uid = output?.uid, uid != soundOutputUID else { return }
        if let old = soundOutputUID { SoundStore.save(sound, for: old) }
        soundOutputUID = uid
        if let saved = SoundStore.load(for: uid), saved != sound {
            sound = saved
            SoundStore.save(saved)
            onSoundChange?()
        }
    }

    /// "Remember for each output" was turned on: the current sound becomes this output's.
    func rememberSoundForOutput() {
        guard !isDemo, let uid = output?.uid else { return }
        SoundStore.save(sound, for: uid)
        soundOutputUID = uid
    }

    /// Mutes or unmutes every microphone.
    func setMicsMuted(_ m: Bool) {
        micsMuted = m
        guard !isDemo else { return }
        unmutableMics = MicMute.apply(m).map(\.name)
        lastInputWrite = .distantPast
        refresh()
    }

    /// After devices come or go: puts back your highest choice of output and microphone, if Timbre switches
    /// automatically and macOS picked something else. Returns what changed, for the notice.
    func applyPriorities() -> [(device: AudioDevice, input: Bool, rank: Int)] {
        guard !isDemo else { return [] }
        let present = Set(pickableOutputs.map(\.uid) + inputs.map(\.uid))
        guard autoSwitch.shouldApply(devices: present) else { return [] }
        var changed: [(AudioDevice, Bool, Int)] = []
        if priorities.inputs.automatic, let best = priorities.inputs.best(among: inputs.map(\.uid)),
           input?.uid != best, let d = inputs.first(where: { $0.uid == best }), AudioSystem.setDefaultInput(d.id) {
            changed.append((d, true, priorities.inputs.rank(of: best) ?? 1))
        }
        // Several outputs playing together is a choice you made: leave it.
        if priorities.outputs.automatic, output?.isMultiOutput != true, let best = priorities.outputs.best(among: pickableOutputs.map(\.uid)),
           output?.uid != best, let d = pickableOutputs.first(where: { $0.uid == best }), AudioSystem.setDefaultOutput(d.id) {
            changed.append((d, false, priorities.outputs.rank(of: best) ?? 1))
        }
        if !changed.isEmpty { refreshDevices() }
        return changed.map { (device: $0.0, input: $0.1, rank: $0.2) }
    }

    /// Turns automatic switching on or off. Turning it on for the first time puts the device in use first.
    func setAutomatic(input: Bool, _ on: Bool) {
        var list = priorities[input]
        list.automatic = on
        if on, let current = input ? self.input : (output?.isMultiOutput == true ? nil : output), list.rank(of: current.uid) != 1,
           !UserDefaults.standard.bool(forKey: "priorities.ordered.\(input ? "in" : "out")") {
            list.promote(current.uid)
        }
        priorities[input] = list
        if on && !isDemo { UserDefaults.standard.set(true, forKey: "priorities.ordered.\(input ? "in" : "out")") }
    }

    func movePriority(input: Bool, _ uid: String, by delta: Int) {
        priorities[input].move(uid, by: delta)
        if !isDemo { UserDefaults.standard.set(true, forKey: "priorities.ordered.\(input ? "in" : "out")") }
    }

    func forgetDevice(input: Bool, _ uid: String) { priorities[input].forget(uid) }

    /// The built-in output first, then the rest by name, like Sound settings.
    private static func order(_ a: AudioDevice, _ b: AudioDevice) -> Bool {
        func rank(_ d: AudioDevice) -> Int {
            switch d.kind {
            case .builtInSpeakers, .builtInMic: return 0
            case .headphones where d.transport == kAudioDeviceTransportTypeBuiltIn: return 1
            case .multiOutput: return 9
            default: return 2
            }
        }
        return rank(a) != rank(b) ? rank(a) < rank(b) : a.name.localizedStandardCompare(b.name) == .orderedAscending
    }

    /// Re-reads which apps use sound.
    func refreshApps() {
        guard !isDemo else { return }
        setIfChanged(\.apps, AppAudio.apps())
    }

    /// Apps with a volume of their own, as the engine needs them.
    var adjustedApps: [Engine.AppStream] {
        apps.compactMap { a in
            let v = appVolumes[a.id] ?? 1, m = appMuted.contains(a.id)
            return v < 0.999 || m ? Engine.AppStream(key: a.id, objects: a.objects, volume: v, muted: m) : nil
        }
    }

    /// Apps for the home page: playing now, or turned down.
    var shownApps: [AudioApp] {
        apps.filter { $0.isPlaying || appVolumes[$0.id] != nil || appMuted.contains($0.id) }
            .sorted { ($0.isPlaying ? 0 : 1, $0.name) < ($1.isPlaying ? 0 : 1, $1.name) }
    }

    func setAppVolume(_ id: String, _ v: Double) {
        let value = min(max(v, 0), 1)
        if value >= 0.995 { appVolumes[id] = nil } else { appVolumes[id] = value }
        if value > 0 { appMuted.remove(id) }
        onSoundChange?()
    }

    func setAppMuted(_ id: String, _ m: Bool) {
        if m { appMuted.insert(id) } else { appMuted.remove(id) }
        onSoundChange?()
    }

    /// Every app back to full volume.
    func resetApps() {
        appVolumes = [:]
        appMuted = []
        onSoundChange?()
    }

    /// Volumes, mutes and the rest that can change without a notification (the panel polls this while open).
    func refresh() {
        guard !isDemo else { return }
        if let o = output {
            let hw = o.isMultiOutput ? group.contains { uid in device(uid).map { AudioSystem.hasVolume($0.id) } ?? false } : AudioSystem.hasVolume(o.id)
            setIfChanged(\.hardwareVolume, hw)
            if Date().timeIntervalSince(lastVolumeWrite) > 1.2 {
                if o.isMultiOutput {
                    var v: [String: Double] = [:]
                    for uid in group { if let d = device(uid), let x = AudioSystem.volume(d.id) { v[uid] = x } }
                    setIfChanged(\.memberVolumes, v)
                    setIfChanged(\.volume, v.values.max() ?? 1)
                    setIfChanged(\.muted, group.allSatisfy { uid in device(uid).flatMap { AudioSystem.isMuted($0.id) } ?? false })
                } else if hw {
                    setIfChanged(\.volume, AudioSystem.volume(o.id) ?? 1)
                    setIfChanged(\.muted, AudioSystem.isMuted(o.id) ?? false)
                } else {
                    setIfChanged(\.volume, softwareVolumes[o.uid] ?? 1)
                    setIfChanged(\.muted, softwareMuted.contains(o.uid))
                }
            }
            if case .output = page { readFormat(o) }
            refreshHeadphones(o)
        }
        if let i = input, Date().timeIntervalSince(lastInputWrite) > 1.2 {
            setIfChanged(\.inputHasVolume, AudioSystem.hasVolume(i.id, input: true))
            setIfChanged(\.inputVolume, AudioSystem.volume(i.id, input: true) ?? 1)
            setIfChanged(\.inputMuted, AudioSystem.isMuted(i.id, input: true) ?? false)
        }
        setIfChanged(\.engineState, Engine.shared.state)
        setIfChanged(\.engineLatency, Engine.shared.addedLatency)
        setIfChanged(\.spatialPersonalized, Engine.shared.processor.spatial?.isPersonalized ?? false)
        setIfChanged(\.accessibilityTrusted, Accessibility.isTrusted)
        setIfChanged(\.launchAtLogin, SMAppService.mainApp.status == .enabled)
        setIfChanged(\.shortcutAvailable, HotKey.shared.available)
        setIfChanged(\.keysWatching, VolumeKeys.shared.isWatching)
    }

    private func readFormat(_ o: AudioDevice) {
        let id = o.isMultiOutput ? (group.first.flatMap { device($0)?.id } ?? o.id) : o.id
        setIfChanged(\.sampleRate, AudioSystem.sampleRate(id))
        setIfChanged(\.sampleRates, AudioSystem.availableSampleRates(id))
        setIfChanged(\.bitDepth, AudioSystem.bitDepth(id))
        setIfChanged(\.deviceLatency, AudioSystem.latencyMilliseconds(id))
    }

    /// Battery and noise control for AirPods and Beats. Only once a Bluetooth output is in use, and at most
    /// every few seconds: the pair reports over Bluetooth.
    private func refreshHeadphones(_ o: AudioDevice) {
        let bluetooth = o.isMultiOutput ? group.compactMap { device($0) }.first(where: \.isBluetooth) : (o.isBluetooth ? o : nil)
        guard let bt = bluetooth else {
            setIfChanged(\.headphones, nil)
            setIfChanged(\.headTrackingAvailable, false)
            return
        }
        let stale = Date().timeIntervalSince(lastHeadphoneRead) > 4 || headphones?.address != Headphones.address(fromAudioUID: bt.uid)
        guard stale, headphoneBusy == nil else { return }
        lastHeadphoneRead = Date()
        Headphones.shared.refresh()
        setIfChanged(\.headphones, Headphones.shared.info(forAudioUID: bt.uid))
        setIfChanged(\.headTrackingAvailable, bt.isHeadphones && Headphones.headTrackingAvailable)
    }

    private func setIfChanged<T: Equatable>(_ key: ReferenceWritableKeyPath<Model, T>, _ value: T) {
        if self[keyPath: key] != value { self[keyPath: key] = value }
    }

    // MARK: Output and input

    /// Plays everything to `d` alone (breaking up a group of several outputs).
    func choose(_ d: AudioDevice) {
        autoSwitch.noteManualChoice()
        guard !isDemo else { output = d; group = []; return }
        if output?.isMultiOutput == true { MultiOutput.set([d.uid]) } else { AudioSystem.setDefaultOutput(d.id) }
        afterOutputChange()
    }

    /// Adds `d` to (or takes it out of) the outputs playing together.
    func toggleInGroup(_ d: AudioDevice) {
        autoSwitch.noteManualChoice()
        var members = isGrouped ? group : (output.map { [$0.uid] } ?? [])
        if let i = members.firstIndex(of: d.uid) { members.remove(at: i) } else { members.append(d.uid) }
        if members.isEmpty { return }   // the only output can't be unticked
        guard !isDemo else { group = members; return }
        MultiOutput.set(members)
        afterOutputChange()
    }

    func chooseInput(_ d: AudioDevice) {
        autoSwitch.noteManualChoice()
        guard !isDemo else { input = d; return }
        AudioSystem.setDefaultInput(d.id)
        refreshDevices()
    }

    private func afterOutputChange() {
        lastVolumeWrite = .distantPast
        refreshDevices()
        onSoundChange?()
    }

    func setVolume(_ v: Double) {
        volume = v
        lastVolumeWrite = Date()
        guard !isDemo, let o = output else { return }
        if o.isMultiOutput {
            for uid in group { if let d = device(uid), AudioSystem.hasVolume(d.id) { AudioSystem.setVolume(d.id, v); memberVolumes[uid] = v } }
            if muted { setMuted(false) }
        } else if hardwareVolume {
            AudioSystem.setVolume(o.id, v)
            if muted, v > 0 { setMuted(false) }
        } else {
            softwareVolumes[o.uid] = v
            if v > 0 { softwareMuted.remove(o.uid); muted = false }
            onSoundChange?()
        }
    }

    func setMemberVolume(_ uid: String, _ v: Double) {
        memberVolumes[uid] = v
        lastVolumeWrite = Date()
        guard !isDemo, let d = device(uid) else { return }
        AudioSystem.setVolume(d.id, v)
        volume = memberVolumes.values.max() ?? v
    }

    func setMuted(_ m: Bool) {
        muted = m
        lastVolumeWrite = Date()
        guard !isDemo, let o = output else { return }
        if o.isMultiOutput {
            for uid in group { if let d = device(uid) { AudioSystem.setMuted(d.id, m) } }
        } else if hardwareVolume && AudioSystem.canMute(o.id) {
            AudioSystem.setMuted(o.id, m)
        } else {
            if m { softwareMuted.insert(o.uid) } else { softwareMuted.remove(o.uid) }
            onSoundChange?()
        }
    }

    func setInputVolume(_ v: Double) {
        inputVolume = v
        lastInputWrite = Date()
        guard !isDemo, let i = input else { return }
        AudioSystem.setVolume(i.id, v, input: true)
    }

    func setInputMuted(_ m: Bool) {
        inputMuted = m
        lastInputWrite = Date()
        guard !isDemo, let i = input else { return }
        AudioSystem.setMuted(i.id, m, input: true)
    }

    /// A device setting changed in Sound Pro: read everything again, and let the engine follow.
    func proChanged() {
        proRevision += 1
        guard !isDemo else { return }
        refreshDevices()
        onSoundChange?()
    }

    func setSampleRate(_ rate: Double) {
        guard !isDemo, let o = output else { sampleRate = rate; return }
        let id = o.isMultiOutput ? (group.first.flatMap { device($0)?.id } ?? o.id) : o.id
        AudioSystem.setSampleRate(id, rate)
        readFormat(o)
        onSoundChange?()
    }

    /// One volume-key press: a step of 1 / `keySteps` (or a quarter of one with ⌥⇧), or mute.
    func volumeKey(step: Double, mute: Bool) {
        if mute { setMuted(!muted); return }
        let steps = Double(settings.keySteps)
        // A whole step lands on the grid (so 16 presses always go from silent to full); a quarter step doesn't.
        let next = step.magnitude < 1 ? volume + step / steps : ((volume * steps).rounded() + step) / steps
        setVolume(min(max(next, 0), 1))
        if muted && step > 0 { setMuted(false) }
    }

    // MARK: Sound

    /// Changes the sound settings, saves them and hands them to the engine.
    func updateSound(_ change: (inout SoundSettings) -> Void) {
        var s = sound
        change(&s)
        guard s != sound else { return }
        sound = s
        guard !isDemo else { return }
        SoundStore.save(s)
        if settings.soundPerOutput, let uid = output?.uid { SoundStore.save(s, for: uid); soundOutputUID = uid }
        onSoundChange?()
    }

    func setEQGain(_ band: Int, _ db: Double) {
        updateSound { s in
            s.eqGains[band] = (min(max(db, EQ.range.lowerBound), EQ.range.upperBound) * 2).rounded() / 2
            s.eqOn = true
        }
    }

    func choosePreset(_ p: EQ.Preset) { updateSound { $0.eqGains = p.gains; $0.eqOn = true } }

    func setSpatial(_ mode: SpatialMode) { updateSound { $0.spatial = mode } }

    func retryEngine() {
        guard !isDemo else { return }
        Engine.shared.retry()
        refresh()
    }

    /// Engine status in a few words, for the panel.
    var engineSummary: String? {
        switch engineState {
        case .running: return nil
        case .off: return nil
        case .failed(let why): return why
        }
    }

    // MARK: Headphones

    func setListeningMode(_ mode: ListeningMode) {
        guard let h = headphones else { return }
        guard !isDemo else { headphones?.listeningMode = mode; return }
        headphoneBusy = mode
        headphoneMessage = nil
        let address = h.address
        DispatchQueue.global(qos: .userInitiated).async {
            let ok = Headphones.shared.setListeningMode(mode, address: address)
            DispatchQueue.main.async {
                self.headphoneBusy = nil
                if ok { self.headphones?.listeningMode = mode }
                else { self.headphoneMessage = "\(h.name) didn't switch to \(mode.label). Try again, or use Control Center." }
                self.lastHeadphoneRead = .distantPast
            }
        }
    }

    // MARK: Settings

    /// Changes Timbre's own settings (Options › Advanced) and applies them.
    func updateSettings(_ change: (inout TimbreSettings) -> Void) {
        var s = settings
        change(&s)
        guard s != settings else { return }
        let old = settings
        settings = s
        guard !isDemo else { return }
        TimbreSettings.current = s
        s.save()
        onSettingsChange?(old, s)
    }

    // MARK: Updates

    /// The newest release newer than this copy that Timbre can check before installing.
    var availableUpdate: Release? { releases.first { $0.version > currentVersion && $0.isCheckable } }

    /// The "Update available" box: shown for a new version unless it was ignored or the box is turned off,
    /// and always while an install is under way or has just failed.
    var showUpdateCard: Bool {
        guard settings.checkForUpdates else { return false }
        if updateWorking != nil { return true }
        guard settings.showUpdateNotice, let update = availableUpdate else { return false }
        return update.version.description != ignoredUpdate
    }

    func syncUpdates() {
        let u = Updater.shared
        setIfChanged(\.releases, u.releases)
        setIfChanged(\.updatePhase, u.phase)
        setIfChanged(\.lastUpdateCheck, u.lastCheck)
        if let w = u.working { setIfChanged(\.updateWorking, w) }
        else if case .failed = u.phase {}   // keep the failed install's box up until it's dismissed
        else { setIfChanged(\.updateWorking, nil) }
    }

    func checkForUpdates() {
        guard !isDemo else { return }
        Updater.shared.check()
    }

    func installUpdate(_ release: Release) {
        guard !isDemo else { return }
        updateWorking = release.version
        Updater.shared.install(release)
    }

    func ignoreUpdate() {
        ignoredUpdate = availableUpdate?.version.description
        if case .failed = updatePhase { updateWorking = nil }
    }

    /// Clears a failed install from the panel.
    func dismissUpdateError() { updateWorking = nil }

    // MARK: Options

    func setLaunchAtLogin(_ on: Bool) {
        guard !isDemo else { launchAtLogin = on; return }
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            NSLog("Timbre: launch at login: %@", error.localizedDescription)
        }
        refresh()
    }

    func openSoundSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.Sound-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
    }

    func openBluetoothSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.BluetoothSettings") {
            NSWorkspace.shared.open(url)
        }
    }
}
