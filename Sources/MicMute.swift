import CoreAudio
import Foundation

/// Mutes every microphone at once, so no app can hear you until you unmute. Microphones with a mute switch are
/// muted with it; ones with only a volume are turned to zero and put back afterwards. A few (some iPhone and USB
/// microphones) have neither, and are reported as ones Timbre can't mute.
enum MicMute {
    private static let savedKey = "micMute.savedVolumes"

    /// Applies `muted` to every microphone connected now. Returns the ones that can't be muted.
    @discardableResult
    static func apply(_ muted: Bool) -> [AudioDevice] {
        var saved = (UserDefaults.standard.dictionary(forKey: savedKey) as? [String: Double]) ?? [:]
        var cannot: [AudioDevice] = []
        for d in AudioSystem.devices() where d.hasInput && !d.isAggregate {
            if AudioSystem.canMute(d.id, input: true) {
                AudioSystem.setMuted(d.id, muted, input: true)
            } else if AudioSystem.hasVolume(d.id, input: true) {
                if muted {
                    let v = AudioSystem.volume(d.id, input: true) ?? 1
                    if v > 0.001 { saved[d.uid] = v }
                    AudioSystem.setVolume(d.id, 0, input: true)
                } else if let v = saved[d.uid] {
                    AudioSystem.setVolume(d.id, v, input: true)
                    saved[d.uid] = nil
                }
            } else {
                cannot.append(d)
            }
        }
        if saved.isEmpty { UserDefaults.standard.removeObject(forKey: savedKey) } else { UserDefaults.standard.set(saved, forKey: savedKey) }
        return cannot
    }
}
