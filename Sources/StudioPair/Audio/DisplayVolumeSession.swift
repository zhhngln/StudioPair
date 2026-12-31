import Foundation
import StudioPairCore

/// Keep the original physical settings until each display can be restored.
/// Never write over another app's direct playback, even during teardown.
@MainActor
final class DisplayVolumeSession {
    private let client: CoreAudioClient
    private static let key = "app.studiopair.audio.displayLevels"
    private var baseline: [String: DisplayLevel]

    init(client: CoreAudioClient) {
        self.client = client
        let data = UserDefaults.standard.data(forKey: Self.key) ?? Data()
        baseline = (try? JSONDecoder().decode([String: DisplayLevel].self, from: data)) ?? [:]
    }

    func capture(_ pair: [AudioEndpoint]) -> [DisplayLevel] {
        for speaker in pair where baseline[speaker.id] == nil {
            if let level = client.displayLevel(speaker) {
                baseline[speaker.id] = DisplayLevel(volume: level.volume, muted: level.muted)
            }
        }
        save()
        return pair.compactMap { baseline[$0.id] }
    }

    func restore(available: [AudioEndpoint], keeping: Set<String> = [], host: Int32?) {
        let candidates = Set(baseline.keys).subtracting(keeping)
        guard !candidates.isEmpty, let busy = ProcessAudioPlayback.busyDisplays(candidates, host: host) else { return }
        for endpoint in available where endpoint.isStudioDisplay && candidates.contains(endpoint.id) {
            guard let saved = baseline[endpoint.id] else { continue }
            // A busy display has passed to another owner. Never surprise that
            // owner by restoring an old setting after their playback ends.
            if busy.contains(endpoint.id) ||
                client.setVolume(saved.volume, muted: saved.muted, on: endpoint, muteChanged: true) {
                baseline.removeValue(forKey: endpoint.id)
            }
        }
        save()
    }

    private func save() {
        UserDefaults.standard.set(try? JSONEncoder().encode(baseline), forKey: Self.key)
    }
}
