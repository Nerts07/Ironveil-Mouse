import CoreGraphics
import Foundation
import os

/// Corrects the wheel for all programs, see `Wheel`. macOS asks this program about each turn of the wheel and about nothing else: no
/// keys, no clicks, no movement. It needs the permission "Accessibility", because it changes what other programs get.
public final class WheelTap: Sendable {
    private struct State: @unchecked Sendable {
        var feel = Wheel.Feel(lines: 3)
        var tap: CFMachPort?
        var loop: CFRunLoop?
    }

    /// The main thread writes it, and the thread of the tap reads it.
    private let state = OSAllocatedUnfairLock(initialState: State())

    public init() {}

    /// For the program that is in front now.
    public var feel: Wheel.Feel {
        get { state.withLock { $0.feel } }
        set { state.withLock { $0.feel = newValue } }
    }

    public var isRunning: Bool { state.withLock { $0.tap.map { CGEvent.tapIsEnabled(tap: $0) } ?? false } }

    /// Returns false without the permission.
    public func start() -> Bool {
        if isRunning { return true }
        stop()
        let me = Unmanaged.passUnretained(self).toOpaque()
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap, eventsOfInterest: 1 << CGEventType.scrollWheel.rawValue,
            callback: { _, type, event, me in
                guard let me else { return Unmanaged.passUnretained(event) }
                Unmanaged<WheelTap>.fromOpaque(me).takeUnretainedValue().handle(type, event)
                return Unmanaged.passUnretained(event)
            }, userInfo: me)
        else { return false }
        state.withLockUnchecked { $0.tap = tap }
        // A thread of its own, so that the wheel never waits for the window of this program.
        let thread = Thread { [self] in
            guard let tap = state.withLockUnchecked({ $0.tap }) else { return }
            state.withLockUnchecked { $0.loop = CFRunLoopGetCurrent() }
            CFRunLoopAddSource(CFRunLoopGetCurrent(), CFMachPortCreateRunLoopSource(nil, tap, 0), .commonModes)
            CGEvent.tapEnable(tap: tap, enable: true)
            CFRunLoopRun()  // until the tap is gone
        }
        thread.name = "wheel"
        thread.qualityOfService = .userInteractive
        thread.start()
        return true
    }

    public func stop() {
        let (tap, loop) = state.withLockUnchecked { state in
            defer { (state.tap, state.loop) = (nil, nil) }
            return (state.tap, state.loop)
        }
        if let tap {
            CGEvent.tapEnable(tap: tap, enable: false)
            CFMachPortInvalidate(tap)
        }
        if let loop { CFRunLoopStop(loop) }
    }

    private func handle(_ type: CGEventType, _ event: CGEvent) {
        // macOS turns a tap off when it once answered too slowly, for example while the Mac was asleep.
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap = state.withLockUnchecked({ $0.tap }) { CGEvent.tapEnable(tap: tap, enable: true) }
            return
        }
        Wheel.correct(event, feel)
    }
}
