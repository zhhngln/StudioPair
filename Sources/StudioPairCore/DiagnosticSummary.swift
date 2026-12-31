import Foundation

/// Only numeric bundle metadata and fixed vocabulary can reach the clipboard.
/// Device identifiers are used locally for deduplication and anonymous ordering.
public enum DiagnosticSummary {
    public enum Audio: Sendable {
        case paired(mode: AudioPairMode, left: AudioEndpoint, right: AudioEndpoint, manual: Bool)
        case single(TestToneSide)
        case off, paused, waiting, demo, unavailable
    }

    public enum Reconnect: String, Sendable {
        case none = "None"
        case checking = "Checking speakers"
        case retrying = "Retrying"
        case connected = "Speakers connected"
        case disconnected = "Pair unavailable"
        case failed = "Failed"
    }

    public struct Routing: Sendable {
        let engine: AudioEngine?
        let mode: EngineMode
        let driver: DriverStatus
        let character: RouterCharacter
        let appCount: Int

        public init(engine: AudioEngine?, mode: EngineMode, driver: DriverStatus, character: RouterCharacter, appCount: Int) {
            self.engine = engine
            self.mode = mode
            self.driver = driver
            self.character = character
            self.appCount = max(0, appCount)
        }

        fileprivate var safeStatus: String {
            func version(_ value: String) -> String {
                guard RouterDriverVersion(value) != nil,
                      value.split(separator: ".").allSatisfy({ $0.count <= 3 }) else { return "Unknown" }
                return "v" + value
            }
            switch driver {
            case .notInstalled: return "Not installed"
            case .incompatible(let value): return value.map { "Incompatible " + version($0) } ?? "Incompatible"
            case .installed(let value): return "Installed " + version(value)
            case .updateAvailable(let current, let next):
                return "Update available " + version(current) + " → " + version(next)
            }
        }
    }

    public static func format(
        version: String?, build: String?, displays: [DisplayEndpoint], audio: Audio,
        balance: Float, launchAtLogin: LoginItemStatus, lastReconnect: Reconnect, routing: Routing? = nil
    ) -> String {
        let versionText = number(version, components: 3, digits: 3)
        let buildText = number(build, components: 1, digits: 6)
        let details = audioDetails(audio, hal: routing?.engine == .hal)
        let summary = """
        StudioPair \(versionText) (build \(buildText))
        Studio Displays: \(displaySummary(displays))
        Pair: \(details.pair)
        Audio mode: \(details.mode)
        L/R mapping: \(details.mapping)
        Balance trim: \(BalanceTrim(balance).formatted)
        Launch at Login: \(launchAtLogin.label)
        Last reconnect: \(lastReconnect.rawValue)
        """
        guard let routing else { return summary }
        return summary + "\n" + """
        Engine: \(routing.engine?.rawValue ?? "Inactive") (\(routing.mode.rawValue))
        Driver: \(routing.safeStatus)
        Character: \(routing.character.title)
        Routed apps: \(routing.appCount)
        """
    }

    private static func number(_ value: String?, components: Int, digits: Int) -> String {
        guard let value, value.utf8.count <= components * (digits + 1) - 1 else { return "Unknown" }
        let parts = value.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == components, parts.allSatisfy({ part in
            (1...digits).contains(part.utf8.count) && part.utf8.allSatisfy { (48...57).contains($0) }
        }) else { return "Unknown" }
        return value
    }

    private static func displaySummary(_ displays: [DisplayEndpoint]) -> String {
        var seen = Set<UInt32>()
        var standard = 0
        var xdr = 0
        var unknown = 0
        for screen in displays where screen.isStudioDisplay && screen.id != 0 && seen.insert(screen.id).inserted {
            if !DeviceMatching.isStudioDisplayScreen(name: screen.name, vendor: screen.vendor) {
                unknown += 1
            } else if DeviceMatching.isXDR(screen.name) {
                xdr += 1
            } else {
                standard += 1
            }
        }
        guard !seen.isEmpty else { return "0" }
        var models: [String] = []
        if standard > 0 { models.append("Studio Display × \(standard)") }
        if xdr > 0 { models.append("Studio Display XDR × \(xdr)") }
        if unknown > 0 { models.append("Unknown × \(unknown)") }
        return "\(seen.count) (\(models.joined(separator: ", ")))"
    }

    private static func speakerModel(_ speaker: AudioEndpoint) -> String {
        guard speaker.isStudioDisplay,
              DeviceMatching.isStudioDisplayAudio(name: speaker.name, manufacturer: speaker.manufacturer)
        else { return "Speaker" }
        return DeviceMatching.isXDR(speaker.name) ? "Studio Display XDR" : "Studio Display"
    }

    private static func audioDetails(_ audio: Audio, hal: Bool = false) -> (pair: String, mode: String, mapping: String) {
        switch audio {
        case .off: return ("Off", "Off", "Inactive")
        case .paused: return ("Paused", "Paused", "Inactive")
        case .waiting: return ("Waiting for two speakers", "Inactive", "Inactive")
        case .demo: return ("Demo", "Inactive", "Current output")
        case .unavailable: return ("Unavailable", "Inactive", "Unavailable")
        case .single(let side):
            let remaining = side == .left ? "left" : "right"
            return ("One speaker", "Failover", "L+R → \(remaining) speaker")
        case .paired(let mode, let left, let right, let manual):
            guard left.id != right.id, left.deviceID != right.deviceID,
                  [left, right].allSatisfy({ speaker in
                      speaker.hasOutput && speaker.deviceID != 0
                          && !speaker.id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                          && (1...1024).contains(speaker.outputChannelCount)
                  }) else { return audioDetails(.unavailable) }
            var l = speakerModel(left)
            var r = speakerModel(right)
            if l == r {
                l += left.id < right.id ? " 1" : " 2"
                r += left.id < right.id ? " 2" : " 1"
            }
            let pair = manual ? "Paired (manual)" : "Paired (automatic)"
            if mode == .mirror {
                return (pair, "Mirror", "L+R → both (L: \(l), R: \(r))")
            }
            if hal { return (pair, "Stereo", "L → \(l) (ch 1), R → \(r) (ch 2)") }
            // AppState has already applied the swap to the endpoint order.
            let map = ChannelMapping.map(mode: mode, swapped: false, leftChannelCount: left.outputChannelCount,
                                         rightChannelCount: right.outputChannelCount)
            return (pair, "Stereo", "L → \(l) (ch \(map.preferredLeft)), R → \(r) (ch \(map.preferredRight))")
        }
    }
}
