import AppKit
import CoreGraphics
import StudioPairCore

@MainActor
enum DisplayEnumerator {
    static func onlineDisplays(previous: [DisplayEndpoint]) -> [DisplayEndpoint]? {
        var count: UInt32 = 0
        guard CGGetOnlineDisplayList(0, nil, &count) == .success else { return nil }
        guard count > 0 else { return [] }
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        let capacity = count
        guard CGGetOnlineDisplayList(capacity, &ids, &count) == .success else { return nil }

        var names: [CGDirectDisplayID: String] = [:]
        for screen in NSScreen.screens {
            if let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID {
                names[id] = screen.localizedName
            }
        }

        return ids.prefix(Int(count)).compactMap { id in
            guard id != kCGNullDirectDisplay, CGDisplayIsBuiltin(id) == 0 else { return nil }
            let vendor = CGDisplayVendorNumber(id)
            let model = CGDisplayModelNumber(id)
            var name = names[id]
            // A hardware mirror may not have an NSScreen. Never inherit the
            // primary's name across models or from an unrelated display.
            let primary = CGDisplayMirrorsDisplay(id)
            if name == nil, primary != kCGNullDirectDisplay, vendor == DeviceMatching.appleVendorID, model != 0 {
                name = previous.first { $0.id == id && $0.vendor == vendor && $0.model == model }?.name
                if name == nil, vendor == CGDisplayVendorNumber(primary), model == CGDisplayModelNumber(primary) {
                    name = names[primary]
                }
            }
            guard let name, DeviceMatching.isStudioDisplayScreen(name: name, vendor: vendor) else { return nil }
            let origin = CGDisplayBounds(id).origin
            return DisplayEndpoint(
                id: id, name: name, originX: Double(origin.x), vendor: vendor, model: model,
                isStudioDisplay: true, originY: Double(origin.y), isMain: id == CGMainDisplayID()
            )
        }
    }
}
