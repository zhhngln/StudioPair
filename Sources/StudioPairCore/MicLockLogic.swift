import Foundation

public enum MicLockLogic {
    public static func restoredInputID(
        pin: MicPin,
        pinnedDeviceID: String?,
        currentDefaultID: String?,
        availableInputIDs: Set<String>,
        lockEnabled: Bool,
        userOverrideActive: Bool
    ) -> String? {
        guard lockEnabled, pin != .off, !userOverrideActive else { return nil }
        guard let pinnedDeviceID, availableInputIDs.contains(pinnedDeviceID) else { return nil }
        if currentDefaultID == pinnedDeviceID {
            return nil
        }
        return pinnedDeviceID
    }
}
