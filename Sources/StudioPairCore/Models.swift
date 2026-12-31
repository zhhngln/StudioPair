import Foundation

public enum AudioPairMode: String, Codable, Sendable, CaseIterable {
    case stereo
    case mirror
}

public enum MicPin: String, Codable, Sendable, CaseIterable {
    case off
    case left
    case right
}

public enum TestToneSide: String, Sendable, Equatable {
    case left
    case right
}

public struct AudioEndpoint: Equatable, Sendable, Identifiable, Hashable {
    /// Names and input properties can settle independently of the speaker.
    public struct OutputIdentity: Equatable, Sendable {
        let uid: String
        let deviceID: UInt32
        let channels: Int
    }

    public var outputIdentity: OutputIdentity {
        OutputIdentity(uid: id, deviceID: deviceID, channels: outputChannelCount)
    }

    public var id: String
    public var deviceID: UInt32
    public var name: String
    public var manufacturer: String
    public var isStudioDisplay: Bool
    public var hasOutput: Bool
    public var hasInput: Bool
    public var outputChannelCount: Int
    public var inputChannelCount: Int

    public init(
        id: String,
        deviceID: UInt32,
        name: String,
        manufacturer: String = "",
        isStudioDisplay: Bool,
        hasOutput: Bool,
        hasInput: Bool,
        outputChannelCount: Int = 0,
        inputChannelCount: Int = 0
    ) {
        self.id = id
        self.deviceID = deviceID
        self.name = name
        self.manufacturer = manufacturer
        self.isStudioDisplay = isStudioDisplay
        self.hasOutput = hasOutput
        self.hasInput = hasInput
        self.outputChannelCount = outputChannelCount
        self.inputChannelCount = inputChannelCount
    }
}

public struct DisplayEndpoint: Equatable, Sendable, Identifiable, Hashable {
    public var id: UInt32
    public var name: String
    public var originX: Double
    public var originY: Double
    public var isMain: Bool
    public var vendor: UInt32
    public var model: UInt32
    public var isStudioDisplay: Bool

    public init(
        id: UInt32,
        name: String,
        originX: Double,
        vendor: UInt32,
        model: UInt32,
        isStudioDisplay: Bool,
        originY: Double = 0,
        isMain: Bool = false
    ) {
        self.id = id
        self.name = name
        self.originX = originX
        self.originY = originY
        self.isMain = isMain
        self.vendor = vendor
        self.model = model
        self.isStudioDisplay = isStudioDisplay
    }
}

public enum PairingStatus: Equatable, Sendable {
    case waitingForTwo
    case dryRun
    case singleFailover(remainingID: String, remainingName: String)
    case paired(leftID: String, rightID: String)
    case restorePreviousDefault(deviceID: String?)
}

public struct PairingSnapshot: Equatable, Sendable {
    public var status: PairingStatus
    public var leftID: String?
    public var rightID: String?
    public var usedManualSelection: Bool
    public var isDryRun: Bool

    public init(
        status: PairingStatus,
        leftID: String? = nil,
        rightID: String? = nil,
        usedManualSelection: Bool = false,
        isDryRun: Bool = false
    ) {
        self.status = status
        self.leftID = leftID
        self.rightID = rightID
        self.usedManualSelection = usedManualSelection
        self.isDryRun = isDryRun
    }
}

public struct StereoChannelMap: Equatable, Sendable {
    public var stacked: Bool
    public var preferredLeft: UInt32
    public var preferredRight: UInt32
    public var leftDisplayOutputChannels: [UInt32]
    public var rightDisplayOutputChannels: [UInt32]

    public init(
        stacked: Bool,
        preferredLeft: UInt32,
        preferredRight: UInt32,
        leftDisplayOutputChannels: [UInt32],
        rightDisplayOutputChannels: [UInt32]
    ) {
        self.stacked = stacked
        self.preferredLeft = preferredLeft
        self.preferredRight = preferredRight
        self.leftDisplayOutputChannels = leftDisplayOutputChannels
        self.rightDisplayOutputChannels = rightDisplayOutputChannels
    }
}

public struct ChannelVolumes: Equatable, Sendable {
    public var left: Float
    public var right: Float

    public init(left: Float, right: Float) {
        self.left = left
        self.right = right
    }
}
