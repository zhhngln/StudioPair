import Foundation

public enum PairingLogic {
    public static func resolve(
        outputs: [AudioEndpoint],
        displays: [DisplayEndpoint],
        previousDefaultID: String?,
        manualLeftID: String?,
        manualRightID: String?,
        preferManual: Bool,
        wasPaired: Bool,
        lastLeftID: String?,
        lastRightID: String?,
        swapped: Bool? = nil
    ) -> PairingSnapshot {
        let available = DeviceMatching.uniqueEndpoints(outputs.filter(\.hasOutput))
        let byID = Dictionary(uniqueKeysWithValues: available.map { ($0.id, $0) })

        if preferManual {
            if let left = manualLeftID, let right = manualRightID, left != right,
               byID[left] != nil, byID[right] != nil {
                return paired(left, right, manual: true)
            }
            // An incomplete edit is never permission to choose different speakers.
            if !wasPaired || manualLeftID != lastLeftID || manualRightID != lastRightID {
                return PairingSnapshot(status: .waitingForTwo, usedManualSelection: true)
            }
        } else if let pair = DeviceMatching.autoPairOutputs(devices: available, displays: displays) {
            // Keep the last known order while display geometry is unavailable on wake.
            // With a known layout, apply the user's swap exactly once.
            let reversed = swapped ?? (lastLeftID == pair.right.id && lastRightID == pair.left.id)
            return reversed ? paired(pair.right.id, pair.left.id) : paired(pair.left.id, pair.right.id)
        }

        let demo = !preferManual && DeviceMatching.studioOutputs(from: available).isEmpty
            && !displays.contains(where: \.isStudioDisplay)
        guard wasPaired else {
            return PairingSnapshot(status: demo ? .dryRun : .waitingForTwo, isDryRun: demo)
        }

        let left = lastLeftID.flatMap { byID[$0] }
        let right = lastRightID.flatMap { byID[$0] }
        if let remaining = left ?? right, (left == nil || right == nil) {
            return PairingSnapshot(
                status: .singleFailover(remainingID: remaining.id, remainingName: remaining.name),
                leftID: left?.id,
                rightID: right?.id,
                usedManualSelection: preferManual
            )
        }

        let restoreID = previousDefaultID.flatMap { byID[$0]?.id }
        return PairingSnapshot(
            status: .restorePreviousDefault(deviceID: restoreID),
            usedManualSelection: preferManual,
            isDryRun: demo
        )
    }

    public static func swap(leftID: String, rightID: String) -> (leftID: String, rightID: String) {
        (rightID, leftID)
    }

    private static func paired(_ left: String, _ right: String, manual: Bool = false) -> PairingSnapshot {
        PairingSnapshot(
            status: .paired(leftID: left, rightID: right),
            leftID: left,
            rightID: right,
            usedManualSelection: manual
        )
    }
}
