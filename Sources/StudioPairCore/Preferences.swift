import Foundation

/// Read existing v0.1 defaults without coercing damaged strings into zero or false.
public struct Preferences: Sendable {
    public static let balanceTrimKey = "balanceTrimPercent"

    public let audioSyncEnabled: Bool
    public let brightnessSyncEnabled: Bool
    public let syncExternalBrightness: Bool
    public let pairMode: AudioPairMode
    public let swapped: Bool
    public let masterVolume: Float
    public let balance: Float
    public let masterBrightness: Float
    public let micPin: MicPin
    public let preferManual: Bool
    public let manualLeftID: String
    public let manualRightID: String
    public let lastLeftID: String?
    public let lastRightID: String?

    public init(_ values: [String: Any]) {
        let boolEncoding = String(cString: NSNumber(value: true).objCType)

        func flag(_ key: String, default fallback: Bool = false) -> Bool {
            guard let number = values[key] as? NSNumber, String(cString: number.objCType) == boolEncoding else {
                return fallback
            }
            return number.boolValue
        }

        func level(_ key: String, default fallback: Float) -> Float {
            guard let number = values[key] as? NSNumber, String(cString: number.objCType) != boolEncoding,
                  number.floatValue.isFinite else { return fallback }
            return number.floatValue
        }

        func uid(_ key: String) -> String? {
            guard let id = values[key] as? String, !AudioIdentifiers.virtualOutputs.contains(id),
                  !id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
            return id
        }

        audioSyncEnabled = flag("audioSyncEnabled", default: true)
        brightnessSyncEnabled = flag("brightnessSyncEnabled", default: true)
        syncExternalBrightness = flag("syncExternalBrightness", default: true)
        pairMode = AudioPairMode(rawValue: values["pairMode"] as? String ?? "") ?? .stereo
        swapped = flag("swapped")
        masterVolume = VolumeMath.clamp(level("masterVolume", default: 0.5))
        if values[Self.balanceTrimKey] != nil {
            balance = BalanceTrim(level(Self.balanceTrimKey, default: 0) / 100).value
        } else {
            // Only legacy values have a 4.5% center dead zone.
            balance = BalanceTrim(VolumeMath.snappedBalance(level("balance", default: 0))).value
        }
        masterBrightness = BrightnessSyncEngine.clamp(level("masterBrightness", default: 0.7))
        micPin = MicPin(rawValue: values["micPin"] as? String ?? "") ?? .off
        preferManual = flag("preferManual")
        let left = uid("manualLeftID")
        let right = uid("manualRightID")
        manualLeftID = left ?? ""
        manualRightID = left == right ? "" : (right ?? "")
        let lastLeft = uid("lastLeftID")
        let lastRight = uid("lastRightID")
        let validPair = lastLeft != nil && lastRight != nil && lastLeft != lastRight
        lastLeftID = validPair ? lastLeft : nil
        lastRightID = validPair ? lastRight : nil
    }
}
