import CoreMotion
import Foundation
import IOBluetooth
import ObjectiveC

/// AirPods and Beats noise control.
enum ListeningMode: UInt8, CaseIterable, Codable {
    case off = 1, noiseCancellation = 2, transparency = 3, adaptive = 4

    var label: String {
        switch self {
        case .off: return "Off"
        case .noiseCancellation: return "Noise Cancellation"
        case .transparency: return "Transparency"
        case .adaptive: return "Adaptive"
        }
    }

    var shortLabel: String {
        switch self {
        case .off: return "Off"
        case .noiseCancellation: return "Noise Control"
        case .transparency: return "Transparency"
        case .adaptive: return "Adaptive"
        }
    }

    var symbol: String {
        switch self {
        case .off: return "person.fill"
        case .noiseCancellation: return "person.wave.2.fill"
        case .transparency: return "person.and.background.dotted"
        case .adaptive: return "sparkles"
        }
    }
}

/// A pair of Apple or Beats headphones that's connected, with what it can do.
struct HeadphoneInfo: Equatable {
    let address: String
    let name: String
    let productID: UInt16
    var model: HeadphoneModel?
    var batteryLeft: Int?
    var batteryRight: Int?
    var batteryCase: Int?
    var batterySingle: Int?
    var listeningMode: ListeningMode?
    var modes: [ListeningMode]
    var earDetection: Bool?

    var hasNoiseControl: Bool { modes.count > 1 }
}

/// Models Timbre recognises by their Bluetooth product ID, for the right name and picture.
/// What a pair can actually do comes from the pair itself, not from this list.
struct HeadphoneModel: Equatable {
    let name: String
    let kind: AudioDevice.Kind
    var adaptive = false

    static let known: [UInt16: HeadphoneModel] = [
        0x2002: .init(name: "AirPods (1st generation)", kind: .airPods),
        0x200F: .init(name: "AirPods (2nd generation)", kind: .airPods),
        0x2013: .init(name: "AirPods (3rd generation)", kind: .airPods),
        0x200E: .init(name: "AirPods Pro", kind: .airPodsPro),
        0x2014: .init(name: "AirPods Pro 2", kind: .airPodsPro, adaptive: true),
        0x2024: .init(name: "AirPods Pro 2 (USB-C)", kind: .airPodsPro, adaptive: true),
        0x200A: .init(name: "AirPods Max", kind: .airPodsMax),
        0x201F: .init(name: "AirPods Max (USB-C)", kind: .airPodsMax),
        0x200B: .init(name: "Powerbeats Pro", kind: .beats),
        0x2011: .init(name: "Beats Studio Buds", kind: .beats),
        0x2012: .init(name: "Beats Fit Pro", kind: .beats),
        0x2017: .init(name: "Beats Studio Pro", kind: .beats),
    ]
}

/// Reads and sets AirPods and Beats features through IOBluetooth, the framework macOS's own Bluetooth
/// settings use. Only touched once a Bluetooth output exists, so Macs without one never see a Bluetooth prompt.
final class Headphones {
    static let shared = Headphones()
    private static let apple: UInt16 = 0x004C

    private var byAddress: [String: HeadphoneInfo] = [:]

    /// The connected Apple or Beats headphones, read fresh.
    @discardableResult
    func refresh() -> [HeadphoneInfo] {
        var found: [String: HeadphoneInfo] = [:]
        for case let device as IOBluetoothDevice in IOBluetoothDevice.pairedDevices() ?? [] where device.isConnected() {
            guard let info = read(device) else { continue }
            found[info.address] = info
        }
        byAddress = found
        return Array(found.values)
    }

    func info(forAudioUID uid: String) -> HeadphoneInfo? {
        guard let address = Self.address(fromAudioUID: uid) else { return nil }
        if let cached = byAddress[address] { return cached }
        return refresh().first { $0.address == address }
    }

    func model(forAudioUID uid: String) -> HeadphoneModel? {
        guard let address = Self.address(fromAudioUID: uid) else { return nil }
        return byAddress[address]?.model
    }

    static func address(fromAudioUID uid: String) -> String? {
        let head = uid.split(separator: ":").first.map(String.init) ?? uid
        let hex = head.replacingOccurrences(of: "-", with: "").lowercased()
        return hex.count == 12 && hex.allSatisfy(\.isHexDigit) ? hex : nil
    }

    /// Sets the noise-control mode and reads it back. False if the headphones didn't take it.
    func setListeningMode(_ mode: ListeningMode, address: String) -> Bool {
        guard let device = device(address), Self.responds(device, "setListeningMode:") else { return false }
        typealias Setter = @convention(c) (AnyObject, Selector, UInt8) -> Void
        let sel = NSSelectorFromString("setListeningMode:")
        unsafeBitCast(device.method(for: sel), to: Setter.self)(device, sel, mode.rawValue)
        // The pair answers over Bluetooth; give it a moment before reading back.
        for _ in 0..<10 {
            usleep(60_000)
            if Self.uint8(device, "listeningMode") == mode.rawValue {
                byAddress[address]?.listeningMode = mode
                return true
            }
        }
        return false
    }

    func setEarDetection(_ on: Bool, address: String) -> Bool {
        guard let device = device(address), Self.responds(device, "setInEarDetect:") else { return false }
        typealias Setter = @convention(c) (AnyObject, Selector, Bool) -> Void
        let sel = NSSelectorFromString("setInEarDetect:")
        unsafeBitCast(device.method(for: sel), to: Setter.self)(device, sel, on)
        byAddress[address]?.earDetection = on
        return true
    }

    /// Whether the connected headphones report head movement (AirPods 3rd generation, Pro, Max, some Beats).
    static var headTrackingAvailable: Bool { CMHeadphoneMotionManager().isDeviceMotionAvailable }

    // MARK: Reading

    private func device(_ address: String) -> IOBluetoothDevice? {
        (IOBluetoothDevice.pairedDevices() ?? []).compactMap { $0 as? IOBluetoothDevice }.first {
            ($0.addressString ?? "").replacingOccurrences(of: "-", with: "").replacingOccurrences(of: ":", with: "").lowercased() == address
        }
    }

    private func read(_ device: IOBluetoothDevice) -> HeadphoneInfo? {
        guard Self.responds(device, "vendorID"), Self.uint16(device, "vendorID") == Self.apple,
              Self.responds(device, "isAdvancedAppleAudioDevice") || Self.responds(device, "listeningMode") else { return nil }
        let product = Self.uint16(device, "productID")
        let address = (device.addressString ?? "").replacingOccurrences(of: "-", with: "").replacingOccurrences(of: ":", with: "").lowercased()
        guard address.count == 12 else { return nil }
        // Only audio devices: keyboards, mice and trackpads are Apple devices too.
        let audio = (device.classOfDevice >> 8) & 0x1F == 0x04 || HeadphoneModel.known[product] != nil
        guard audio else { return nil }
        let model = HeadphoneModel.known[product]
        func battery(_ s: String) -> Int? {
            guard Self.responds(device, s) else { return nil }
            let v = Int(Self.uint8(device, s))
            return v > 0 && v <= 100 ? v : nil
        }
        var modes: [ListeningMode] = []
        let anc = Self.responds(device, "isANCSupported") && Self.bool(device, "isANCSupported")
        let transparency = Self.responds(device, "isTransparencySupported") && Self.bool(device, "isTransparencySupported")
        if anc || transparency {
            modes.append(.off)
            if transparency { modes.append(.transparency) }
            if anc && model?.adaptive == true { modes.append(.adaptive) }
            if anc { modes.append(.noiseCancellation) }
        }
        let current = Self.responds(device, "listeningMode") ? ListeningMode(rawValue: Self.uint8(device, "listeningMode")) : nil
        let earSupported = Self.responds(device, "isInEarDetectionSupported") && Self.bool(device, "isInEarDetectionSupported")
        return HeadphoneInfo(address: address, name: device.name ?? model?.name ?? "Headphones", productID: product, model: model,
                             batteryLeft: battery("batteryPercentLeft"), batteryRight: battery("batteryPercentRight"),
                             batteryCase: battery("batteryPercentCase"), batterySingle: battery("batteryPercentSingle"),
                             listeningMode: modes.isEmpty ? nil : current, modes: modes,
                             earDetection: earSupported && Self.responds(device, "inEarDetect") ? Self.bool(device, "inEarDetect") : nil)
    }

    private static func responds(_ o: NSObject, _ s: String) -> Bool { o.responds(to: NSSelectorFromString(s)) }

    private static func uint8(_ o: NSObject, _ s: String) -> UInt8 {
        typealias F = @convention(c) (AnyObject, Selector) -> UInt8
        let sel = NSSelectorFromString(s)
        return unsafeBitCast(o.method(for: sel), to: F.self)(o, sel)
    }

    private static func uint16(_ o: NSObject, _ s: String) -> UInt16 {
        typealias F = @convention(c) (AnyObject, Selector) -> UInt16
        let sel = NSSelectorFromString(s)
        return unsafeBitCast(o.method(for: sel), to: F.self)(o, sel)
    }

    private static func bool(_ o: NSObject, _ s: String) -> Bool {
        typealias F = @convention(c) (AnyObject, Selector) -> Bool
        let sel = NSSelectorFromString(s)
        return unsafeBitCast(o.method(for: sel), to: F.self)(o, sel)
    }
}
