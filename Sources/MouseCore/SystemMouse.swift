import Foundation
import IOKit
import IOKit.hid
import IOKit.hidsystem

/// A mouse as macOS lists it.
struct SystemMouse: Mouse {
    private let service: IOHIDServiceClient
    /// The connection to macOS that the mouse came from. The mouse does not hold it itself, and without it, each call ends in a crash.
    private let client: IOHIDEventSystemClient
    let id: UInt64

    static func all() -> [any Mouse] {
        let client = IOHIDEventSystemClientCreateSimpleClient(kCFAllocatorDefault)
        let services = IOHIDEventSystemClientCopyServices(client) as? [IOHIDServiceClient] ?? []
        return services.compactMap { service in
            guard IOHIDServiceClientConformsTo(service, UInt32(kHIDPage_GenericDesktop), UInt32(kHIDUsage_GD_Mouse)) != 0,
                  let id = IOHIDServiceClientGetRegistryID(service) as? UInt64 else { return nil }
            return SystemMouse(service: service, client: client, id: id)
        }
    }

    var isOrdinary: Bool {
        func value(_ key: String) -> Any? { IOHIDServiceClientCopyProperty(service, key as CFString) }
        return Self.isOrdinary(
            isBuiltIn: value(kIOHIDBuiltInKey) as? Bool ?? false, vendor: value(kIOHIDVendorIDKey) as? Int,
            acceleration: value(kIOHIDPointerAccelerationTypeKey) as? String)
    }

    /// Apple has one number for cables and another one for Bluetooth. A trackpad says that it wants to be treated as one.
    static func isOrdinary(isBuiltIn: Bool, vendor: Int?, acceleration: String?) -> Bool {
        !isBuiltIn && ![0x05AC, 0x004C].contains(vendor) && [nil, kIOHIDMouseAccelerationTypeKey].contains(acceleration)
    }

    func set(acceleration: Int) {
        _ = IOHIDServiceClientSetProperty(service, kIOHIDMouseAccelerationTypeKey as CFString, acceleration as CFNumber)
    }

    /// The "Tracking speed" in System Settings, which the player may have changed meanwhile.
    static func userSpeed() -> Int {
        if let speed = UserDefaults.standard.object(forKey: "com.apple.mouse.scaling") as? Double { return fixed(speed) }
        let client = IOHIDEventSystemClientCreateSimpleClient(kCFAllocatorDefault)
        return IOHIDEventSystemClientCopyProperty(client, kIOHIDMouseAccelerationTypeKey as CFString) as? Int ?? fixed(0.6875)
    }

    static func fixed(_ value: Double) -> Int { Int((value * 65536).rounded()) }
}

/// Tells when something like a mouse was connected. It hears of the device only, not of what the hand does, so it needs no permission.
@MainActor
final class MouseArrivals {
    private let port = IONotificationPortCreate(kIOMainPortDefault)
    private var list: io_iterator_t = 0
    private let arrived: () -> Void
    private var wait: Task<Void, Never>?

    init(_ arrived: @escaping () -> Void) {
        self.arrived = arrived
        guard let port else { return }
        IONotificationPortSetDispatchQueue(port, .main)
        let mouse: [String: Any] = [
            kIOProviderClassKey: kIOHIDDeviceKey,
            kIOHIDDeviceUsagePairsKey: [[kIOHIDDeviceUsagePageKey: kHIDPage_GenericDesktop, kIOHIDDeviceUsageKey: kHIDUsage_GD_Mouse]],
        ]
        let me = Unmanaged.passUnretained(self).toOpaque()
        IOServiceAddMatchingNotification(port, kIOMatchedNotification, mouse as CFDictionary, { me, list in
            MouseArrivals.empty(list)
            guard let me else { return }
            let arrivals = Unmanaged<MouseArrivals>.fromOpaque(me).takeUnretainedValue()
            MainActor.assumeIsolated { arrivals.waitForMacOS() }
        }, me, &list)
        Self.empty(list)  // those that are there already. macOS says nothing more before this
    }

    /// macOS needs a moment before it lists the device, and then gives it the usual speed. A slow one is caught by the second try.
    private func waitForMacOS() {
        wait?.cancel()
        wait = Task { [weak self] in
            for pause in [0.5, 2] {
                try? await Task.sleep(for: .seconds(pause))
                guard !Task.isCancelled else { return }
                self?.arrived()
            }
        }
    }

    private nonisolated static func empty(_ list: io_iterator_t) {
        while case let device = IOIteratorNext(list), device != 0 { IOObjectRelease(device) }
    }

    /// Has to be called before the last reference goes, because macOS knows this object only by its address.
    func stop() {
        wait?.cancel()
        if list != 0 { IOObjectRelease(list) }
        if let port { IONotificationPortDestroy(port) }
    }
}
