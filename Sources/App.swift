import AppKit
import SwiftUI

final class PanelWindow: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = Model()
    private var statusItem: NSStatusItem!
    private var panel: PanelWindow!
    private var hosting: NSHostingView<RootView>!
    private var refreshTimer: Timer?
    private var clickMonitor: Any?
    private var keyMonitor: Any?
    private var pendingDevices: DispatchWorkItem?
    private var contentSize = CGSize(width: 320, height: 560)
    private var termSource: DispatchSourceSignal?

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = statusItem.button {
            button.image = MenuBarIcon.image(symbol: TimbreSettings.current.icon, marked: false)
            button.target = self
            button.action = #selector(statusItemClicked)
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
        buildPanel()

        model.onSizeChange = { [weak self] size in self?.fit(size) }
        model.onSettingsChange = { [weak self] old, new in self?.settingsChanged(old, new) }
        model.onSoundChange = { [weak self] in self?.applyEngine() }
        model.onPreviewHUD = { [weak self] in self?.previewHUD() }
        HotKey.shared.action = { [weak self] in
            guard let self else { return }
            self.panel.isVisible ? self.closePanel() : self.showPanel(atPointer: self.model.settings.openOnClickedScreen)
        }
        HotKey.shared.register(TimbreSettings.current.shortcut)
        HotKey.shared.micDown = { [weak self] in self?.micShortcut(down: true) }
        HotKey.shared.micUp = { [weak self] in self?.micShortcut(down: false) }
        HotKey.shared.registerMic(TimbreSettings.current.micShortcut)
        if model.micsMuted || TimbreSettings.current.micShortcutMode == .hold && TimbreSettings.current.micShortcut != .off {
            model.setMicsMuted(true)
        }

        VolumeKeys.shared.decide = { [weak self] in self?.keysWanted ?? false }
        VolumeKeys.shared.onPress = { [weak self] step, mute in self?.volumeKey(step: step, mute: mute) }
        Engine.shared.onChange = { [weak self] in
            DispatchQueue.main.async { self?.model.refresh(); self?.applyMenuBar() }
        }
        Updater.shared.useTestFeedIfSet()
        Updater.shared.onChange = { [weak self] in self?.model.syncUpdates() }
        model.syncUpdates()

        // A leftover multi-output device from a run that didn't finish cleanly is still a valid group; keep it.
        model.refreshDevices()
        applyEngine()
        VolumeKeys.shared.configure(enabled: model.settings.volumeKeys != .off)
        applyMenuBar()

        AudioSystem.watch { [weak self] in self?.devicesChanged() }
        model.refreshApps()
        AppAudio.watch { [weak self] in self?.appsChanged() }

        // build.sh --install and the updater end Timbre with SIGTERM / exit(): stop the engine and let go of the keys first.
        signal(SIGTERM, SIG_IGN)
        let term = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        term.setEventHandler { [weak self] in
            if self?.model.micsMuted == true { MicMute.apply(false) }
            VolumeKeys.shared.stop(); Engine.shared.stop(); exit(0)
        }
        term.resume()
        termSource = term

        // Lets scripts and Shortcuts open the panel (see README).
        DistributedNotificationCenter.default().addObserver(forName: .init("com.ranbirdhall.timbre.toggle"), object: nil, queue: .main) { [weak self] _ in
            guard let self else { return }
            self.panel.isVisible ? self.closePanel() : self.showPanel()
        }

        // Updates: a first check shortly after launch, then every six hours; auto-install when it's quiet.
        DispatchQueue.main.asyncAfter(deadline: .now() + 8) { [weak self] in self?.checkForUpdatesIfDue(force: true) }
        updateTimer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            self?.checkForUpdatesIfDue(force: false)
            self?.autoInstallIfQuiet()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        // Muting lasts while Timbre runs (its menu bar icon shows it): give the microphones back on quit.
        // They're muted again the next time Timbre opens.
        if model.micsMuted { MicMute.apply(false) }
        VolumeKeys.shared.stop()
        Engine.shared.stop()
    }

    // MARK: Sound

    /// Hands the current sound settings and output to the engine (which starts, changes or stops to match).
    private func applyEngine() {
        guard let o = model.output else { Engine.shared.stop(); return }
        var r = Engine.Request(sound: model.sound, outputs: [o])
        r.apps = model.adjustedApps
        if !model.hardwareVolume && !o.isMultiOutput {
            r.softwareVolume = model.softwareVolumes[o.uid] ?? 1
            r.softwareMuted = model.softwareMuted.contains(o.uid)
        }
        Engine.shared.apply(r)
        model.refresh()
        VolumeKeys.shared.update()
        applyMenuBar()
    }

    /// Devices came or went, or another app changed the output: re-read everything, then follow with the engine.
    /// Changes come in bursts (a Bluetooth device connecting fires several), so wait for them to settle.
    private func devicesChanged() {
        pendingDevices?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.model.refreshDevices()
            // A microphone that connects while they're all muted is muted too.
            if self.model.micsMuted { self.model.setMicsMuted(true) }
            let switched = self.model.applyPriorities()
            if self.model.settings.showSwitchNotices, let last = switched.last {
                let what = last.input ? "Microphone" : "Output"
                let others = switched.count > 1 ? " · and \(switched[0].device.name)" : ""
                SwitchNotice.shared.show(title: last.device.name, subtitle: "\(what) · your \(ordinal(last.rank)) choice\(others)",
                                         symbol: last.input ? "mic.fill" : last.device.symbol,
                                         under: self.statusItem.button?.window?.frame)
            }
            self.applyEngine()
        }
        pendingDevices = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: work)
    }

    /// The microphone shortcut: press to mute or unmute, or (Hold to talk) unmuted only while it's held.
    private func micShortcut(down: Bool) {
        let hold = model.settings.micShortcutMode == .hold
        if hold { model.setMicsMuted(!down) } else if down { model.setMicsMuted(!model.micsMuted) } else { return }
        if !hold || down {
            let muted = model.micsMuted
            let note = model.unmutableMics.isEmpty ? (muted ? "No app can hear you" : "Apps can hear you again")
                                                   : "Can't mute \(model.unmutableMics.joined(separator: ", "))"
            SwitchNotice.shared.show(title: muted ? "Microphones Muted" : (hold ? "Talking" : "Microphones On"), subtitle: note,
                                     symbol: muted ? "mic.slash.fill" : "mic.fill", under: statusItem.button?.window?.frame)
        }
        applyMenuBar()
    }

    private var pendingApps: DispatchWorkItem?

    /// Apps started or stopped using sound. An app with a volume of its own may have new processes to tap.
    private func appsChanged() {
        pendingApps?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            let before = self.model.adjustedApps
            self.model.refreshApps()
            if self.model.adjustedApps != before { self.applyEngine() }
        }
        pendingApps = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: work)
    }

    /// Timbre takes the volume keys for outputs macOS can't set the volume of, or for every output with Always.
    private var keysWanted: Bool {
        switch model.settings.volumeKeys {
        case .off: return false
        case .always: return model.output != nil
        case .automatic: return model.output.map { !model.hardwareVolume || $0.isMultiOutput } ?? false
        }
    }

    private func volumeKey(step: Double, mute: Bool) {
        model.refresh()
        model.volumeKey(step: step, mute: mute)
        if model.settings.showVolumeHUD {
            VolumeHUD.shared.show(level: model.volume, muted: model.muted, device: model.outputTitle, position: model.settings.hudPosition)
        }
        if model.settings.showLevelInMenuBar { applyMenuBar() }
    }

    private func previewHUD() {
        guard model.settings.showVolumeHUD else { return }
        VolumeHUD.shared.show(level: model.volume, muted: model.muted, device: model.outputTitle, position: model.settings.hudPosition)
    }

    // MARK: Updates

    private var updateTimer: Timer?
    private var autoInstallFailed: [Version: Date] = [:]
    static let updateInterval: TimeInterval = 6 * 3600

    private func checkForUpdatesIfDue(force: Bool) {
        guard model.settings.checkForUpdates, !Updater.shared.phase.isBusy else { return }
        let due = Updater.shared.lastCheck.map { Date().timeIntervalSince($0) > Self.updateInterval } ?? true
        if force || due { Updater.shared.check() }
    }

    /// With "Install updates automatically" on: install a new version once the panel is closed and the Mac
    /// has had no keyboard or mouse input for two minutes. A version that failed waits six hours before a retry.
    private func autoInstallIfQuiet() {
        let s = model.settings
        guard s.checkForUpdates, s.autoInstallUpdates, !panel.isVisible, !Updater.shared.phase.isBusy,
              let update = model.availableUpdate, update.version.description != model.ignoredUpdate else { return }
        if let failed = autoInstallFailed[update.version], Date().timeIntervalSince(failed) < Self.updateInterval { return }
        let idle = CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: CGEventType(rawValue: ~0)!)
        guard idle >= 120 else { return }
        model.updateWorking = update.version
        Updater.shared.install(update) { [weak self] result in
            if case .failure = result { self?.autoInstallFailed[update.version] = Date() }
        }
    }

    // MARK: Panel

    static let cornerRadius: CGFloat = 22

    /// A borderless window's shadow is drawn from its shape when it was last computed: redo it after the
    /// panel changes size, or the old outline shows as pointy corners against dark backgrounds.
    private func refreshShadow() {
        for delay in [0.0, 0.12] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                guard let panel = self?.panel, panel.isVisible else { return }
                panel.display()
                panel.invalidateShadow()
            }
        }
    }

    private func buildPanel() {
        panel = PanelWindow(contentRect: NSRect(x: 0, y: 0, width: 320, height: 460),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .popUpMenu
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        panel.isMovable = false
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .utilityWindow

        hosting = NSHostingView(rootView: RootView(model: model))
        hosting.sizingOptions = []
        hosting.autoresizingMask = [.width, .height]
        hosting.wantsLayer = true
        applyPanelLook()
    }

    private var panelLook: PanelStyle?

    private func applyPanelLook() {
        let look = model.settings.panelStyle.resolved
        guard look != panelLook, let panel, let hosting else { return }
        panelLook = look
        dressPanel(panel, hosting: hosting, look: look, glassRadius: Self.cornerRadius)
        if panel.isVisible { refreshShadow() }
    }

    @objc private func statusItemClicked() {
        if NSApp.currentEvent?.type == .rightMouseUp {
            closePanel()
            let menu = NSMenu()
            menu.addItem(withTitle: "Timbre Options…", action: #selector(openOptions), keyEquivalent: "").target = self
            menu.addItem(withTitle: "Sound Settings…", action: #selector(openSoundSettings), keyEquivalent: "").target = self
            menu.addItem(.separator())
            menu.addItem(withTitle: "Quit Timbre", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
            statusItem.menu = menu
            statusItem.button?.performClick(nil)
            statusItem.menu = nil
            return
        }
        panel.isVisible ? closePanel() : showPanel(atPointer: model.settings.openOnClickedScreen)
    }

    // MARK: Settings

    private var levelTimer: Timer?

    private func settingsChanged(_ old: TimbreSettings, _ new: TimbreSettings) {
        if old.shortcut != new.shortcut {
            HotKey.shared.register(new.shortcut)
            model.shortcutAvailable = HotKey.shared.available
        }
        if old.micShortcut != new.micShortcut || old.micShortcutMode != new.micShortcutMode {
            HotKey.shared.registerMic(new.micShortcut)
            model.micShortcutAvailable = HotKey.shared.micAvailable
            // Hold to talk keeps the microphones muted until the shortcut is held; leaving it unmutes them.
            let holding = new.micShortcut != .off && new.micShortcutMode == .hold
            let held = old.micShortcut != .off && old.micShortcutMode == .hold
            if holding != held { model.setMicsMuted(holding) }
        }
        if new.soundPerOutput && !old.soundPerOutput { model.rememberSoundForOutput() }
        if new.checkForUpdates && !old.checkForUpdates { Updater.shared.check() }
        if old.volumeKeys != new.volumeKeys {
            if new.volumeKeys != .off && !Accessibility.isTrusted { Accessibility.requestTrust() }
            VolumeKeys.shared.configure(enabled: new.volumeKeys != .off)
        }
        if !new.showVolumeHUD { VolumeHUD.shared.hide() }
        if old.panelStyle != new.panelStyle { applyPanelLook() }
        applyMenuBar()
    }

    /// The menu bar icon: the chosen symbol, a dot while sound effects are on, and optionally the volume.
    func applyMenuBar() {
        guard let button = statusItem?.button else { return }
        let s = model.settings
        let marked = Engine.shared.state.isRunning && model.sound.isActive
        // While every microphone is muted, the icon says so.
        button.image = MenuBarIcon.image(symbol: model.micsMuted ? "mic.slash.fill" : s.icon, marked: marked)
        if s.showLevelInMenuBar, model.output != nil {
            statusItem.length = NSStatusItem.variableLength
            button.imagePosition = .imageLeading
            button.font = .monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
            button.title = model.muted ? " Muted" : " \(Int((model.volume * 100).rounded()))%"
        } else {
            button.title = ""
            button.imagePosition = .imageOnly
            statusItem.length = marked ? NSStatusItem.variableLength : NSStatusItem.squareLength
        }
        if s.showLevelInMenuBar, levelTimer == nil {
            levelTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
                self?.model.refresh(); self?.applyMenuBar()
            }
        } else if !s.showLevelInMenuBar, let t = levelTimer {
            t.invalidate(); levelTimer = nil
        }
    }

    @objc private func openOptions() { showPanel(); model.page = .options }
    @objc private func openSoundSettings() { model.openSoundSettings() }

    private var anchorToPointer = false

    func showPanel(atPointer: Bool = false) {
        anchorToPointer = atPointer
        model.page = .main
        model.refreshDevices()
        model.refreshApps()
        hosting.layoutSubtreeIfNeeded()
        let fitting = hosting.fittingSize
        place(fitting.height > 100 ? fitting : contentSize)
        panel.orderFrontRegardless()
        panel.makeKey()
        refreshShadow()
        statusItem.button?.highlight(true)

        checkForUpdatesIfDue(force: false)
        refreshTimer?.invalidate()
        refreshTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            guard let self else { return }
            self.model.refresh()
            // Which apps are playing changes without a notification; follow it while the panel is open.
            let before = self.model.adjustedApps
            self.model.refreshApps()
            if self.model.adjustedApps != before { self.applyEngine() }
        }
        clickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]) { [weak self] _ in
            self?.closePanel()
        }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, event.keyCode == 53 else { return event }   // Escape
            if self.model.page != .main { self.model.page = .main } else { self.closePanel() }
            return nil
        }
    }

    func closePanel() {
        guard panel.isVisible else { return }
        panel.orderOut(nil)
        statusItem.button?.highlight(false)
        refreshTimer?.invalidate(); refreshTimer = nil
        if let m = clickMonitor { NSEvent.removeMonitor(m); clickMonitor = nil }
        if let m = keyMonitor { NSEvent.removeMonitor(m); keyMonitor = nil }
        model.page = .main
    }

    private func place(_ size: CGSize) {
        guard let button = statusItem.button, let window = button.window else { return }
        var item = window.convertToScreen(button.convert(button.bounds, to: nil))
        var screen = window.screen ?? NSScreen.main ?? NSScreen.screens[0]
        // With several displays each menu bar shows the icon; open under the one that was clicked.
        let mouse = NSEvent.mouseLocation
        if anchorToPointer, let clicked = NSScreen.screens.first(where: { $0.frame.contains(mouse) }), clicked != screen {
            screen = clicked
            item = NSRect(x: mouse.x - item.width / 2, y: clicked.visibleFrame.maxY, width: item.width, height: 0)
        }
        let visible = screen.visibleFrame
        let top = min(item.minY - 6, visible.maxY)
        let available = max(top - visible.minY - 8, 200)
        if abs(model.maxPanelHeight - available) > 0.5 { model.maxPanelHeight = available }
        let width = max(size.width, 320), height = min(max(size.height, 60), available)
        var x = item.minX - 10
        x = min(max(x, visible.minX + 8), visible.maxX - width - 8)
        panel.setFrame(NSRect(x: x, y: top - height, width: width, height: height), display: true)
        refreshShadow()
    }

    private func fit(_ size: CGSize) {
        guard size.height > 0 else { return }
        contentSize = size
        if panel.isVisible {
            let f = panel.frame
            let height = min(size.height, model.maxPanelHeight)
            guard abs(f.height - height) > 0.5 else { return }
            panel.setFrame(NSRect(x: f.minX, y: f.maxY - height, width: f.width, height: height), display: true)
            refreshShadow()
        }
    }
}

/// The panel window for a look: Liquid Glass today, frosted for Yosemite and Big Sur, and for the older looks a
/// see-through window whose surface, edges and shadow the content draws itself. Moves `hosting` into the new backing.
func dressPanel(_ panel: NSWindow, hosting: NSView, look: PanelStyle, glassRadius: CGFloat) {
    hosting.removeFromSuperview()
    let radius = panelCornerRadius(look, glass: glassRadius)
    // Clip everything (scroll view, scroll bar) to the panel's rounded shape, so no square corner pokes out.
    hosting.wantsLayer = true
    hosting.layer?.cornerRadius = radius
    hosting.layer?.cornerCurve = .continuous
    hosting.layer?.masksToBounds = radius > 0
    panel.hasShadow = look != .macintosh && look != .platinum      // those draw a one-point shadow of their own
    panel.appearance = look.forcesLight ? NSAppearance(named: .aqua) : nil
    switch look {
    case .glass: panel.contentView = roundedGlass(around: hosting, cornerRadius: radius, fallback: .popover)
    case .bigSur, .yosemite:
        let fx = roundedFrost(around: hosting, cornerRadius: radius)
        (fx as? NSVisualEffectView)?.material = look == .yosemite ? .menu : .popover
        panel.contentView = fx
    default: panel.contentView = clearBacking(around: hosting)
    }
}

/// The panel's corner radius in each look (the older ones draw their own square corners).
func panelCornerRadius(_ look: PanelStyle, glass: CGFloat) -> CGFloat {
    switch look.resolved {
    case .glass: return glass
    case .bigSur: return 12
    case .yosemite: return 5
    default: return 0
    }
}
