import Foundation

/// A device Timbre has seen, remembered by its ID so it keeps its place while it's away.
struct KnownDevice: Codable, Equatable, Identifiable {
    var uid: String
    var name: String
    var symbol: String
    var id: String { uid }
}

/// Your order of preference for outputs or for microphones: first choice at the top.
struct PriorityList: Codable, Equatable {
    /// Switch to the highest connected device whenever something connects or disconnects.
    var automatic = false
    var order: [KnownDevice] = []

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        automatic = (try? c.decode(Bool.self, forKey: .automatic)) ?? false
        order = ((try? c.decode([KnownDevice].self, forKey: .order)) ?? []).reduce(into: []) { list, d in
            if !d.uid.isEmpty, !list.contains(where: { $0.uid == d.uid }) { list.append(d) }   // no blanks, no duplicates
        }
    }

    /// 1 for the first choice; nil for a device not in the list.
    func rank(of uid: String) -> Int? { order.firstIndex { $0.uid == uid }.map { $0 + 1 } }

    /// The highest-ranked device among `connected`, or nil when none of them is in the list.
    func best(among connected: [String]) -> String? {
        order.first { d in connected.contains(d.uid) }?.uid
    }

    /// Adds devices not seen before at the bottom, and keeps names and icons up to date.
    mutating func learn(_ devices: [AudioDevice]) {
        for d in devices {
            if let i = order.firstIndex(where: { $0.uid == d.uid }) {
                if order[i].name != d.name || order[i].symbol != d.symbol { order[i].name = d.name; order[i].symbol = d.symbol }
            } else {
                order.append(KnownDevice(uid: d.uid, name: d.name, symbol: d.symbol))
            }
        }
    }

    /// Moves a device up (negative) or down (positive) the list.
    mutating func move(_ uid: String, by delta: Int) {
        guard let i = order.firstIndex(where: { $0.uid == uid }) else { return }
        let j = min(max(i + delta, 0), order.count - 1)
        guard i != j else { return }
        let d = order.remove(at: i)
        order.insert(d, at: j)
    }

    /// Puts a device first.
    mutating func promote(_ uid: String) { move(uid, by: -order.count) }

    mutating func forget(_ uid: String) { order.removeAll { $0.uid == uid } }
}

/// Both lists, saved together in Timbre's preferences. Device names stay on this Mac.
struct Priorities: Codable, Equatable {
    var outputs = PriorityList()
    var inputs = PriorityList()

    static let key = "priorities"

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        outputs = (try? c.decode(PriorityList.self, forKey: .outputs)) ?? PriorityList()
        inputs = (try? c.decode(PriorityList.self, forKey: .inputs)) ?? PriorityList()
    }

    subscript(input: Bool) -> PriorityList {
        get { input ? inputs : outputs }
        set { if input { inputs = newValue } else { outputs = newValue } }
    }

    static func load() -> Priorities {
        guard let data = UserDefaults.standard.data(forKey: key),
              let p = try? JSONDecoder().decode(Priorities.self, from: data) else { return Priorities() }
        return p
    }

    func save() {
        if let data = try? JSONEncoder().encode(self) { UserDefaults.standard.set(data, forKey: Self.key) }
    }
}

/// Decides when Timbre steps in. macOS switches to whatever connected last; Timbre puts back your highest choice,
/// but only when devices come or go (and for a few seconds after, while macOS finishes its own switching). A device
/// you pick yourself, here or anywhere else, stays until the next time something connects or disconnects.
struct AutoSwitchClock {
    private(set) var lastDeviceChange = Date.distantPast
    private(set) var lastManualChoice = Date.distantPast
    private var known: Set<String>?
    /// How long after a device comes or goes macOS may still be switching on its own.
    static let settle: TimeInterval = 4

    /// Call with every device list read. Returns true while Timbre should apply the priority lists.
    mutating func shouldApply(devices uids: Set<String>, now: Date = Date()) -> Bool {
        if let known, known != uids { lastDeviceChange = now }
        let first = known == nil
        known = uids
        if first { return false }      // launching isn't a connection: leave things as they are
        return now.timeIntervalSince(lastDeviceChange) < Self.settle && lastManualChoice < lastDeviceChange
    }

    /// You picked a device yourself: Timbre leaves it until devices change again.
    mutating func noteManualChoice(now: Date = Date()) { lastManualChoice = now }
}
