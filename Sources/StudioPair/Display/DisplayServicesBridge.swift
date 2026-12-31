import CoreGraphics
import Foundation

final class DisplayServicesBridge {
    private typealias CanChangeFn = @convention(c) (CGDirectDisplayID) -> Bool
    private typealias GetFn = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    private typealias SetFn = @convention(c) (CGDirectDisplayID, Float) -> Int32
    private typealias ChangedFn = @convention(c) (CGDirectDisplayID, Double) -> Void

    private var handle: UnsafeMutableRawPointer?
    private var canChangeFn: CanChangeFn?
    private var getFn: GetFn?
    private var setFn: SetFn?
    private var changedFn: ChangedFn?

    private var isAvailable = false

    init() {
        load()
    }

    deinit {
        if let handle {
            dlclose(handle)
        }
    }

    func canChangeBrightness(_ displayID: CGDirectDisplayID) -> Bool {
        isAvailable && CGDisplayIsOnline(displayID) != 0 && CGDisplayIsAsleep(displayID) == 0
            && (canChangeFn?(displayID) ?? true)
    }

    func brightness(of displayID: CGDirectDisplayID) -> Float? {
        guard canChangeBrightness(displayID), let getFn else { return nil }
        var value: Float = 0
        let status = getFn(displayID, &value)
        guard status == 0, value.isFinite else { return nil }
        return min(max(value, 0), 1)
    }

    func setBrightness(_ value: Float, on displayID: CGDirectDisplayID) -> Bool {
        guard value.isFinite, canChangeBrightness(displayID), let setFn else { return false }
        let clamped = min(max(value, 0), 1)
        let status = setFn(displayID, clamped)
        if status == 0 {
            changedFn?(displayID, Double(clamped))
            return true
        }
        return false
    }

    private func load() {
        let path = "/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices"
        handle = dlopen(path, RTLD_LAZY)
        guard let handle else {
            isAvailable = false
            return
        }
        canChangeFn = loadSymbol(handle, "DisplayServicesCanChangeBrightness")
        getFn = loadSymbol(handle, "DisplayServicesGetBrightness")
        setFn = loadSymbol(handle, "DisplayServicesSetBrightness")
        changedFn = loadSymbol(handle, "DisplayServicesBrightnessChanged")
        isAvailable = getFn != nil && setFn != nil
    }

    private func loadSymbol<T>(_ handle: UnsafeMutableRawPointer, _ name: String) -> T? {
        guard let symbol = dlsym(handle, name) else { return nil }
        return unsafeBitCast(symbol, to: T.self)
    }
}
