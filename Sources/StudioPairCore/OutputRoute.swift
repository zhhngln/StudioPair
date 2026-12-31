import Foundation

/// Tracks only routes StudioPair actually selected. A change to another live
/// output is a user choice, while losing the managed device calls for recovery.
public struct OutputRoute: Equatable, Sendable {
    public static let aggregateID = "app.studiopair.aggregate"
    public private(set) var previousID: String?
    public private(set) var managedID: String?
    public private(set) var isPaused = false

    public init() {}

    public mutating func observe(currentID: String?, managedDeviceAvailable: Bool) {
        guard let currentID else { return }
        if currentID == Self.aggregateID || currentID == AudioIdentifiers.device {
            isPaused = false
        } else if let managedID, currentID != managedID, managedDeviceAvailable {
            self.managedID = nil
            previousID = currentID
            isPaused = true
        }
    }

    public mutating func pause(for id: String) {
        previousID = id
        managedID = nil
        isPaused = true
    }

    public mutating func didSelect(_ id: String, replacing currentID: String?) {
        if managedID == nil, let currentID, !AudioIdentifiers.virtualOutputs.contains(currentID) {
            previousID = currentID
        }
        managedID = id
        isPaused = false
    }

    public func restoreID(currentID: String?, available: Set<String>) -> String? {
        guard let managedID, let previousID, available.contains(previousID),
              currentID != previousID,
              currentID == managedID || currentID == nil || !available.contains(managedID) else { return nil }
        return previousID
    }
}
