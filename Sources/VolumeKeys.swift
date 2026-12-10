import AppKit
import CoreGraphics

/// The keyboard's volume and mute keys, for outputs macOS can't set the volume of: HDMI and DisplayPort
/// speakers, and several outputs at once. For those Timbre sets the volume itself and shows its own bar.
/// For everything else the keys stay with macOS, unless you choose Always in Advanced Settings.
///
/// Timbre asks macOS only for special-key events (volume, brightness, media), never for key presses, and lets
/// every one it doesn't need straight through. Taking keys away from macOS needs Accessibility permission.
final class VolumeKeys {
    static let shared = VolumeKeys()

    /// Whether Timbre should take the keys right now (for the output in use).
    var decide: (() -> Bool)?
    /// A key went down (or repeated while held). `step` is +1 / −1 (or ±0.25 with ⌥⇧); `mute` for the mute key.
    var onPress: ((_ step: Double, _ mute: Bool) -> Void)?

    // NX_SYSDEFINED, NX_SUBTYPE_AUX_CONTROL_BUTTONS and NX_KEYTYPE_SOUND_UP / _DOWN / _MUTE (IOKit's ev_keymap.h).
    static let systemDefined: UInt32 = 14
    static let auxControlButtons: Int16 = 8
    static let upCode = 0, downCode = 1, muteCode = 7
    static let specialKeysMask = CGEventMask(1) << CGEventMask(systemDefined)

    private var tap: CFMachPort?
    private var tapSource: CFRunLoopSource?
    private var enabled = false
    /// Presses Timbre has taken (for the self-test).
    private(set) var taken = 0
    var isWatching: Bool { tap != nil }

    func configure(enabled: Bool) {
        self.enabled = enabled
        update()
    }

    /// Takes or lets go of the keys for the output in use. Cheap: call it whenever the output changes.
    func update() {
        if enabled, decide?() == true { startTap() } else { stopTap() }
    }

    func stop() { stopTap() }

    private func startTap() {
        guard tap == nil, AXIsProcessTrusted() else { return }
        guard let port = CGEvent.tapCreate(tap: .cghidEventTap, place: .headInsertEventTap, options: .defaultTap,
                                           eventsOfInterest: Self.specialKeysMask, callback: volumeKeyTap, userInfo: nil) else { return }
        tap = port
        tapSource = CFMachPortCreateRunLoopSource(nil, port, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), tapSource, .commonModes)
        CGEvent.tapEnable(tap: port, enable: true)
    }

    private func stopTap() {
        guard let port = tap else { return }
        CGEvent.tapEnable(tap: port, enable: false)
        if let tapSource { CFRunLoopRemoveSource(CFRunLoopGetMain(), tapSource, .commonModes) }
        CFMachPortInvalidate(port)
        tap = nil; tapSource = nil
    }

    /// Which volume key a special-key event is, and whether it's the key going down.
    static func volumeKey(_ event: CGEvent) -> (code: Int, keyDown: Bool)? {
        guard let ns = NSEvent(cgEvent: event), ns.subtype.rawValue == auxControlButtons else { return nil }
        let code = (ns.data1 & 0xFFFF_0000) >> 16
        guard code == upCode || code == downCode || code == muteCode else { return nil }
        return (code, (ns.data1 & 0xFF00) >> 8 == 0xA)
    }

    fileprivate func handle(_ type: CGEventType, _ event: CGEvent) -> Unmanaged<CGEvent>? {
        let pass = Unmanaged.passUnretained(event)
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return pass
        }
        // Brightness, media and every other special key go straight on.
        guard type.rawValue == Self.systemDefined, let key = Self.volumeKey(event) else { return pass }
        let flags = event.flags
        let option = flags.contains(.maskAlternate), shift = flags.contains(.maskShift)
        // ⌥ alone opens Sound settings, as it always has.
        if option && !shift { return pass }
        if key.keyDown {   // macOS repeats these itself while the key is held
            taken += 1
            let fine = option && shift
            let code = key.code
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                if code == Self.muteCode { self.onPress?(0, true) }
                else { self.onPress?((code == Self.upCode ? 1 : -1) * (fine ? 0.25 : 1), false) }
            }
        }
        return nil   // the key-up too, so macOS never sees half a press
    }
}

private func volumeKeyTap(proxy: CGEventTapProxy, type: CGEventType, event: CGEvent, info: UnsafeMutableRawPointer?) -> Unmanaged<CGEvent>? {
    VolumeKeys.shared.handle(type, event)
}
