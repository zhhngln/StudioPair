import AppKit
import Foundation
import StudioPairCore

struct RoutingApp: Identifiable, Equatable {
    let id: String
    let name: String
    let playing: Bool
}

enum RoutingAppCatalog {
    @MainActor
    static func running() -> [Int32: String] {
        var result: [Int32: String] = [:]
        for app in NSWorkspace.shared.runningApplications where !app.isTerminated {
            result[app.processIdentifier] = app.bundleIdentifier
        }
        return result
    }

    @MainActor
    static func applications(rules: AppRoutingRules) -> [RoutingApp] {
        let active = ProcessAudioPlayback.activeOutputs()
        let running = NSWorkspace.shared.runningApplications.filter { !$0.isTerminated }
        var titles: [String: String] = [:]
        var playing: Set<String> = []
        for app in running where app.activationPolicy == .regular {
            guard let id = app.bundleIdentifier, id != AudioIdentifiers.app else { continue }
            titles[id] = app.localizedName ?? id
        }
        for stream in active {
            let owner = ResponsibleProcess.processID(responsibleFor: stream.processID) ?? stream.processID
            let app = running.first { $0.processIdentifier == owner }
            guard let id = app?.bundleIdentifier ?? stream.bundleID,
                  id != AudioIdentifiers.app, id != "com.apple.audio.Core-Audio-Driver-Service.helper" else { continue }
            playing.insert(id)
            titles[id] = app?.localizedName ?? titles[id] ?? id
        }
        for id in rules.choices.keys where titles[id] == nil {
            let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id)
            titles[id] = url?.deletingPathExtension().lastPathComponent ?? id
        }
        return titles.map { RoutingApp(id: $0.key, name: $0.value, playing: playing.contains($0.key)) }
            .sorted { a, b in
                if a.playing != b.playing { return a.playing }
                let order = a.name.localizedStandardCompare(b.name)
                return order == .orderedSame ? a.id < b.id : order == .orderedAscending
            }
    }

    // Recursive bundle enumeration is only performed by the worker actor.
    static func routingBundleIdentifiers(
        forAppAt appURL: URL,
        primaryBundleIdentifier: String
    ) -> [String] {
        let bundleExtensions = Set(["app", "xpc"])
        var bundleIdentifiers = [primaryBundleIdentifier]
        let searchRoots = [
            appURL.appendingPathComponent("Contents/Frameworks"),
            appURL.appendingPathComponent("Contents/Helpers"),
            appURL.appendingPathComponent("Contents/XPCServices"),
            appURL.appendingPathComponent("Contents/PlugIns"),
            appURL.appendingPathComponent("Contents/Library/LoginItems")
        ]

        for root in searchRoots where FileManager.default.fileExists(atPath: root.path) {
            guard let enumerator = FileManager.default.enumerator(
                at: root,
                includingPropertiesForKeys: [.isDirectoryKey],
                options: [.skipsHiddenFiles]
            ) else {
                continue
            }

            for case let url as URL in enumerator {
                guard bundleExtensions.contains(url.pathExtension.lowercased()) else { continue }
                if let bundleIdentifier = Bundle(url: url)?.bundleIdentifier {
                    bundleIdentifiers.append(bundleIdentifier)
                }
                enumerator.skipDescendants()
            }
        }

        bundleIdentifiers.append(contentsOf: AppRoutingRules.aliases(for: primaryBundleIdentifier))
        return Array(Set(bundleIdentifiers)).sorted()
    }
}
