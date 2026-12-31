import AppKit
import CoreGraphics
import IOKit

@MainActor
enum StudioDisplayScreenMatcher {
    static func screen(forAudioDeviceUID audioDeviceUID: String) -> NSScreen? {
        guard let usbSerial = usbSerial(fromAudioDeviceUID: audioDeviceUID),
              let containerIdentifier = usbContainerIdentifier(forSerial: usbSerial),
              let displaySerial = displaySerial(containing: containerIdentifier) else {
            return nil
        }

        return NSScreen.screens.first { screen in
            guard let displayID = screen.deviceDescription[
                NSDeviceDescriptionKey("NSScreenNumber")
            ] as? CGDirectDisplayID else {
                return false
            }
            return CGDisplaySerialNumber(displayID) == displaySerial
        }
    }

    static func usbSerial(fromAudioDeviceUID audioDeviceUID: String) -> String? {
        audioDeviceUID
            .split(separator: ":")
            .map(String.init)
            .first { $0.hasPrefix("00008030-") }
    }

    static func edid(
        _ edid: Data,
        containsContainerIdentifier containerIdentifier: UUID
    ) -> Bool {
        var identifierBytes = containerIdentifier.uuid
        return withUnsafeBytes(of: &identifierBytes) { bytes in
            edid.range(of: Data(bytes)) != nil
        }
    }

    private static func usbContainerIdentifier(forSerial serial: String) -> UUID? {
        services(matching: "IOUSBHostDevice") { service in
            guard property("USB Product Name", of: service) as? String == "Studio Display",
                  property("USB Serial Number", of: service) as? String == serial,
                  let identifier = property("kUSBContainerID", of: service) as? String else {
                return nil
            }
            return UUID(uuidString: identifier)
        }
    }

    private static func displaySerial(containing containerIdentifier: UUID) -> UInt32? {
        services(matching: "IOPortTransportStateDisplayPort") { service in
            guard let metadata = property("Metadata", of: service) as? [String: Any],
                  metadata["ProductName"] as? String == "StudioDisplay",
                  let serialNumber = metadata["SerialNumber"] as? NSNumber,
                  let edidData = metadata["EDID"] as? Data,
                  edid(edidData, containsContainerIdentifier: containerIdentifier) else {
                return nil
            }
            return serialNumber.uint32Value
        }
    }

    private static func services<Result>(
        matching className: String,
        find: (io_service_t) -> Result?
    ) -> Result? {
        guard let matchingDictionary = IOServiceMatching(className) else { return nil }
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(
            kIOMainPortDefault,
            matchingDictionary,
            &iterator
        ) == KERN_SUCCESS else {
            return nil
        }
        defer { IOObjectRelease(iterator) }

        var service = IOIteratorNext(iterator)
        while service != IO_OBJECT_NULL {
            let result = find(service)
            IOObjectRelease(service)
            if let result {
                return result
            }
            service = IOIteratorNext(iterator)
        }
        return nil
    }

    private static func property(_ key: String, of service: io_registry_entry_t) -> Any? {
        IORegistryEntryCreateCFProperty(
            service,
            key as CFString,
            kCFAllocatorDefault,
            0
        )?.takeRetainedValue()
    }
}
