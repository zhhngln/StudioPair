import Foundation

public enum AudioIdentifiers {
    public static let app = "app.studiopair.StudioPair"
    public static let bundle = "app.studiopair.AudioDevice"
    public static let executable = "StudioPairAudioDevice"
    public static let driver = executable + ".driver"
    public static let device = "StudioPairAudioDevice_UID"
    public static let box = "StudioPairAudioBox_UID"
    public static let model = "StudioPairAudioDevice_ModelUID"
    public static let privateTarget = "app.studiopair.DriverTargetAggregate"
    public static let factory = "69C12FE4-E848-40E2-A384-35CA92999B52"
    // Core Audio discovers all HAL factories by the shared kAudioServerPlugInTypeUUID.
    public static let pluginType = "443ABAB8-E7B3-491A-B985-BEB9187030DB"
    public static let settings: UInt32 = 0x7370_7374 // spst
    public static let status: UInt32 = 0x7370_7373 // spss
    public static let virtualOutputs: Set<String> = [device, privateTarget, OutputRoute.aggregateID]
}

public enum EngineMode: String, CaseIterable, Sendable {
    case automatic = "Automatic"
    case driverless = "Driverless"
}

public enum AudioEngine: String, Sendable {
    case hal = "HAL"
    case aggregate = "Aggregate"

    public static func select(mode: EngineMode, driver: DriverStatus, speakers: [AudioEndpoint]) -> Self {
        guard mode == .automatic, case .installed = driver, speakers.count == 2,
              speakers[0].id != speakers[1].id, speakers[0].deviceID != speakers[1].deviceID,
              speakers.allSatisfy({ $0.isStudioDisplay && $0.hasOutput && $0.deviceID != 0 &&
                  !$0.id.isEmpty && !AudioIdentifiers.virtualOutputs.contains($0.id) })
        else { return .aggregate }
        return .hal
    }
}

public extension AudioPairMode {
    var driverValue: String { self == .stereo ? "stereo" : "mono" }
}

/// The bundle on disk and the instance loaded by Core Audio can differ during an update.
public enum DriverStatus: Equatable, Sendable {
    case notInstalled
    case installed(String)
    case updateAvailable(installed: String, bundled: String)
    case incompatible(String?)

    public static func evaluate(present: Bool, validIdentity: Bool, installed: String?,
                                bundled: String?, loaded: RouterDriverStatus?) -> Self {
        guard present else { return .notInstalled }
        guard validIdentity, let installed, let version = RouterDriverVersion(installed) else {
            return .incompatible(nil)
        }
        if let bundled, let available = RouterDriverVersion(bundled), version < available {
            return .updateAvailable(installed: installed, bundled: bundled)
        }
        guard let loaded, loaded.isCompatible, let live = loaded.driverVersion,
              RouterDriverVersion(live) == version, version >= RouterDriverVersion.minimum else {
            return .incompatible(installed)
        }
        return .installed(installed)
    }

    public var title: String {
        switch self {
        case .notInstalled: "Not installed"
        case .installed(let version): "Installed v\(version)"
        case .updateAvailable(let installed, let bundled): "Update available · v\(installed) → v\(bundled)"
        case .incompatible(let version): version.map { "Incompatible · v\($0)" } ?? "Incompatible"
        }
    }
}

public struct RouterDriverStatus: Equatable, Sendable {
    public let instance: Int64
    public let driverVersion: String?
    public let protocolVersion: Int
    public let capabilities: Set<String>
    public let ready: Bool
    public let hidden: Bool
    public let published: Bool
    public let targetDevices: [String]
    public let targetMode: String
    public let hardwareVolume: Bool
    public let character: Double
    public let hostProcessID: Int32?
    public let latencyMilliseconds: Double

    public init?(dictionary: [String: Any]) {
        guard let version = dictionary["protocolVersion"] as? Int else { return nil }
        protocolVersion = version
        instance = (dictionary["instance"] as? NSNumber)?.int64Value ?? 0
        driverVersion = dictionary["driverVersion"] as? String
        capabilities = Set(dictionary["capabilities"] as? [String] ?? [])
        ready = dictionary["ready"] as? Bool ?? false
        hidden = dictionary["hidden"] as? Bool ?? true
        published = dictionary["published"] as? Bool ?? false
        targetDevices = dictionary["targetDevices"] as? [String] ?? []
        targetMode = dictionary["targetMode"] as? String ?? ""
        hardwareVolume = (dictionary["displayVolume"] as? String) == "hardware"
        character = (dictionary["character"] as? NSNumber)?.doubleValue ?? 0
        hostProcessID = (dictionary["hostProcessID"] as? NSNumber)?.int32Value
        latencyMilliseconds = (dictionary["latencyMilliseconds"] as? NSNumber)?.doubleValue ?? 0
    }

    public static let required: Set<String> = [
        "driverOwnedTargetAggregate", "targetOutputReadiness", "settingsDictionary", "processRoutes",
        "latencyReporting", "displayVolumeCurve", "hardwareDisplayVolume", "character"
    ]

    public var isCompatible: Bool {
        protocolVersion == 1 && Self.required.isSubset(of: capabilities)
    }

    public func isReady(deviceUIDs: [String], mode: AudioPairMode) -> Bool {
        isCompatible && ready && published && !hidden && deviceUIDs.count == 2 &&
            deviceUIDs[0] != deviceUIDs[1] && targetDevices == deviceUIDs && targetMode == mode.driverValue
    }
}

/// Driver builds use numeric CFBundleVersion values, independently of app releases.
public struct RouterDriverVersion: Equatable, Comparable, Sendable {
    static let minimum = RouterDriverVersion("1.3.4")!
    private let components: [UInt]

    public init?(_ value: String) {
        let parts = value.split(separator: ".", omittingEmptySubsequences: false)
        guard (1...3).contains(parts.count) else { return nil }
        var numbers: [UInt] = []
        for part in parts {
            guard !part.isEmpty, part.utf8.allSatisfy({ (48...57).contains($0) }),
                  let number = UInt(part) else { return nil }
            numbers.append(number)
        }
        components = numbers + Array(repeating: 0, count: 3 - numbers.count)
    }

    public static func < (lhs: Self, rhs: Self) -> Bool {
        lhs.components.lexicographicallyPrecedes(rhs.components)
    }
}
