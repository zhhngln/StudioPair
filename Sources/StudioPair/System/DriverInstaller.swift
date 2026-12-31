import Foundation
import StudioPairCore

struct DriverInventory: Equatable, Sendable {
    let status: DriverStatus
    let canInstall: Bool
    let canRemove: Bool
    let otherDriverPresent: Bool
}

enum DriverInstaller {
    enum Action: String, Sendable {
        case install, update, uninstall
    }

    enum Failure: Error {
        case cancelled, invalidBundle, maintenance, verification
    }

    private static let directory = URL(fileURLWithPath: "/Library/Audio/Plug-Ins/HAL", isDirectory: true)
    private static let installed = directory.appendingPathComponent(AudioIdentifiers.driver)
    private static let resources = Bundle.main.bundleURL.appendingPathComponent("Contents/Resources/Drivers")
    private static let embedded = resources.appendingPathComponent(AudioIdentifiers.driver)
    private static let script = resources.appendingPathComponent("manage-router-driver.sh")

    // Bundle caches metadata across replacements. Always read Info.plist from disk.
    private static func metadata(_ url: URL) -> (owned: Bool, version: String?) {
        let contents = url.appendingPathComponent("Contents")
        let info = contents.appendingPathComponent("Info.plist")
        let binary = contents.appendingPathComponent("MacOS/" + AudioIdentifiers.executable)
        guard [url, contents, info, binary].allSatisfy({
            (try? $0.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) != true
        }), let data = try? Data(contentsOf: info),
        let values = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
        values["CFBundleIdentifier"] as? String == AudioIdentifiers.bundle,
        values["CFBundleExecutable"] as? String == AudioIdentifiers.executable else { return (false, nil) }
        guard FileManager.default.isExecutableFile(atPath: binary.path) else { return (true, nil) }
        return (true, values["CFBundleVersion"] as? String)
    }

    static func inventory(loaded: RouterDriverStatus?) -> DriverInventory {
        let disk = metadata(installed)
        let shipped = metadata(embedded)
        let present = FileManager.default.fileExists(atPath: installed.path)
        let status = DriverStatus.evaluate(present: present, validIdentity: disk.owned, installed: disk.version,
                                           bundled: shipped.version, loaded: loaded)
        let bundledVersion = shipped.version.flatMap(RouterDriverVersion.init)
        let downgrade = disk.version.flatMap(RouterDriverVersion.init).map { current in
            bundledVersion.map { current > $0 } ?? true
        } ?? false
        return DriverInventory(
            status: status,
            canInstall: (!present || disk.owned) && bundledVersion != nil && !downgrade &&
                FileManager.default.isReadableFile(atPath: script.path),
            canRemove: disk.owned,
            // Presence only. Never inspect or manage another product's bundle.
            otherDriverPresent: FileManager.default.fileExists(
                atPath: directory.appendingPathComponent("NearfieldAudioDevice.driver").path
            )
        )
    }

    /// This runs on a worker. The system authorization dialog owns all credentials.
    static func perform(_ action: Action) throws {
        let manager = FileManager.default
        let expected = metadata(embedded).version
        guard Bundle.main.bundleIdentifier == AudioIdentifiers.app,
              let program = try? String(contentsOf: script, encoding: .utf8) else { throw Failure.invalidBundle }
        var arguments = [action.rawValue]
        if action != .uninstall {
            guard expected.flatMap(RouterDriverVersion.init) != nil else { throw Failure.invalidBundle }
            _ = try run("/usr/bin/codesign", ["--verify", "--strict", "--deep", embedded.path])
            let details = try run("/usr/bin/codesign", ["-d", "--verbose=4", embedded.path])
            guard let line = details.split(whereSeparator: \.isNewline).first(where: { $0.hasPrefix("CDHash=") })
            else { throw Failure.invalidBundle }
            arguments += [embedded.path, String(line.dropFirst(7))]
        }
        _ = try run("/usr/bin/codesign", ["--verify", "--strict", Bundle.main.bundleURL.path])

        // Pass a snapshot of the signed, packaged script and positional arguments.
        // No AppleScript interpolation, source tree search, or root-side signing.
        let command = "/bin/bash -c " + quote(program) + " studiopair " + arguments.map(quote).joined(separator: " ")
        let authorization = """
        on run argv
            do shell script (item 1 of argv) with administrator privileges with prompt "StudioPair needs administrator approval to manage its audio driver. System audio will restart briefly."
        end run
        """
        _ = try run("/usr/bin/osascript", ["-e", authorization, command])
        if action == .uninstall {
            guard !manager.fileExists(atPath: installed.path) else { throw Failure.verification }
        } else {
            guard metadata(installed).version == expected else { throw Failure.verification }
        }
    }

    private static func quote(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    private static func run(_ executable: String, _ arguments: [String]) throws -> String {
        let process = Process()
        let pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.standardOutput = pipe
        process.standardError = pipe
        try process.run()
        let output = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            throw output.contains("(-128)") ? Failure.cancelled : Failure.maintenance
        }
        return output
    }
}
