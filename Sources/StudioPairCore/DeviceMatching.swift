import Foundation

public enum DeviceMatching {
    public static let appleVendorID: UInt32 = 0x610

    public static func isStudioDisplayName(_ name: String) -> Bool {
        let normalized = name.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        return normalized.range(of: "studio display", options: [.caseInsensitive, .diacriticInsensitive]) != nil
    }

    public static func isStudioDisplayAudio(name: String, manufacturer: String) -> Bool {
        // "Display Audio" alone also describes unrelated Apple displays.
        isStudioDisplayName(name) || (manufacturer.localizedCaseInsensitiveContains("apple")
            && name.localizedCaseInsensitiveContains("StudioDisplay"))
    }

    /// A virtual device can have the same user-visible name as a panel.
    /// Require a physical transport even for a matching USB product ID.
    package static func isPhysicalStudioAudio(
        name: String, manufacturer: String, model: String, uid: String,
        physicalTransport: Bool, aggregate: Bool
    ) -> Bool {
        guard physicalTransport, !aggregate, !AudioIdentifiers.virtualOutputs.contains(uid) else { return false }
        return isStudioDisplayAudio(name: name, manufacturer: manufacturer) ||
            isStudioDisplayName(model) || model.uppercased().contains(":05AC:1114") ||
            uid.localizedCaseInsensitiveContains(":Studio Display:")
    }

    public static func isStudioDisplayScreen(name: String, vendor: UInt32) -> Bool {
        guard !name.localizedCaseInsensitiveContains("built-in") else { return false }
        return isStudioDisplayName(name) || (vendor == appleVendorID && name.localizedCaseInsensitiveContains("StudioDisplay"))
    }

    /// HAL can briefly report the same UID twice during a reconnect.
    public static func uniqueEndpoints(_ endpoints: [AudioEndpoint]) -> [AudioEndpoint] {
        var seen = Set<String>()
        return endpoints.filter {
            !$0.id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && seen.insert($0.id).inserted
        }
    }

    public static func studioOutputs(from devices: [AudioEndpoint]) -> [AudioEndpoint] {
        uniqueEndpoints(devices.filter { $0.hasOutput && $0.isStudioDisplay })
    }

    public static func studioInputs(from devices: [AudioEndpoint]) -> [AudioEndpoint] {
        uniqueEndpoints(devices.filter { $0.hasInput && $0.isStudioDisplay })
    }

    public static func sortedLeftToRight(_ displays: [DisplayEndpoint]) -> [DisplayEndpoint] {
        displays.sorted { lhs, rhs in
            if lhs.originX != rhs.originX { return lhs.originX < rhs.originX }
            if lhs.originY != rhs.originY { return lhs.originY < rhs.originY }
            return lhs.id < rhs.id
        }
    }

    public static func displayPair(_ displays: [DisplayEndpoint]) -> [DisplayEndpoint] {
        var seen = Set<UInt32>()
        let ordered = sortedLeftToRight(displays.filter { $0.isStudioDisplay && seen.insert($0.id).inserted })
        guard let first = ordered.first, let last = ordered.last, first.id != last.id else { return [] }
        return [first, last]
    }

    /// Speaker swaps must not change which screen drives external brightness.
    public static func brightnessTargets(_ displays: [DisplayEndpoint]) -> [DisplayEndpoint] {
        let pair = displayPair(displays)
        return pair.last?.isMain == true ? Array(pair.reversed()) : pair
    }

    /// For identical models there is no reliable speaker UID in Core Graphics.
    /// Once the user has confirmed an order, follow a physical layout reversal
    /// only when the same two panels are still independently positioned.
    public static func identicalDisplaysExchangedSides(
        previous: [DisplayEndpoint], current: [DisplayEndpoint]
    ) -> Bool {
        let before = displayPair(previous)
        let after = displayPair(current)
        guard before.count == 2, after.count == 2,
              before[0].id == after[1].id, before[1].id == after[0].id,
              before[0].model == before[1].model, after[0].model == before[0].model,
              after[1].model == before[1].model,
              isXDR(after[0].name) == isXDR(after[1].name) else { return false }
        return (before[0].originX != before[1].originX || before[0].originY != before[1].originY) &&
            (after[0].originX != after[1].originX || after[0].originY != after[1].originY)
    }

    public static func autoPairOutputs(
        devices: [AudioEndpoint],
        displays: [DisplayEndpoint]
    ) -> (left: AudioEndpoint, right: AudioEndpoint)? {
        let outputs = studioOutputs(from: devices).sorted(by: ordered)
        guard outputs.count >= 2 else { return nil }

        let pair = displayPair(displays)
        if let first = pair.first, let last = pair.last,
           let left = matchSpeaker(for: first, in: outputs),
           let right = matchSpeaker(for: last, in: outputs.filter({ $0.id != left.id })) {
            return (left, right)
        }
        return (outputs[0], outputs[1])
    }

    public static func matchSpeaker(for display: DisplayEndpoint, in outputs: [AudioEndpoint]) -> AudioEndpoint? {
        let family = outputs.filter { isXDR($0.name) == isXDR(display.name) }
        return family.first { $0.name.localizedCaseInsensitiveContains(display.name) } ?? family.first
    }

    public static func microphone(
        pin: MicPin,
        devices: [AudioEndpoint],
        leftSpeakerID: String?,
        rightSpeakerID: String?,
        displays: [DisplayEndpoint]
    ) -> AudioEndpoint? {
        guard pin != .off else { return nil }
        let speakerID = pin == .left ? leftSpeakerID : rightSpeakerID
        let inputs = studioInputs(from: devices).sorted(by: ordered)
        let speakers = studioOutputs(from: devices).sorted(by: ordered)

        if let speakerID {
            // Includes manually paired duplex devices. Never substitute a laptop mic.
            if let duplex = devices.first(where: { $0.id == speakerID && $0.hasInput }) {
                return duplex
            }
            guard let speaker = speakers.first(where: { $0.id == speakerID }) else { return nil }
            let family = speakers.filter { isXDR($0.name) == isXDR(speaker.name) }
            let mics = inputs.filter { isXDR($0.name) == isXDR(speaker.name) }
            guard family.count == mics.count, let index = family.firstIndex(of: speaker) else { return nil }
            return mics[index]
        }

        let pair = displayPair(displays)
        guard let display = (pin == .left ? pair.first : pair.last) else { return nil }
        let sameModel = pair.filter { isXDR($0.name) == isXDR(display.name) }
        if sameModel.count == 1 { return matchMic(for: display, in: inputs) }
        let matches = inputs.filter { isXDR($0.name) == isXDR(display.name) }
        guard matches.count == sameModel.count else { return nil }
        return pin == .left ? matches.first : matches.last
    }

    public static func matchMic(for display: DisplayEndpoint, in inputs: [AudioEndpoint]) -> AudioEndpoint? {
        let matches = studioInputs(from: inputs).filter { isXDR($0.name) == isXDR(display.name) }
        return matches.count == 1 ? matches.first : nil
    }

    static func isXDR(_ name: String) -> Bool {
        name.localizedCaseInsensitiveContains("xdr")
    }

    private static func ordered(_ lhs: AudioEndpoint, _ rhs: AudioEndpoint) -> Bool {
        let order = lhs.name.localizedStandardCompare(rhs.name)
        return order == .orderedSame ? lhs.id < rhs.id : order == .orderedAscending
    }
}
