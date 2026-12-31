import CoreGraphics
import Foundation
import os

/// Corrects the wheel for all programs, see `Wheel`, and swipes in games, see `Trackpad`. macOS asks this program about scrolling and
/// about nothing else: no keys, no clicks, no movement. It needs the permission "Accessibility", because it changes what other programs get.
public final class WheelTap: Sendable {
    private struct State: @unchecked Sendable {
        var wish = Wish()
        var trackpad = Trackpad()
        var tap: CFMachPort?
        var loop: CFRunLoop?
    }

    /// The main thread writes it, and the thread of the tap reads it.
    private let state = OSAllocatedUnfairLock(initialState: State())

    public init() {}

    /// What to do for the program that is in front now.
    public struct Wish: Equatable, Sendable {
        /// Nil leaves the wheel as it is.
        public var wheel: Wheel.Feel?
        /// Nil leaves the trackpad as it is, as for every program that is no game.
        public var swipes: Swipes?

        public init(wheel: Wheel.Feel? = nil, swipes: Swipes? = nil) { (self.wheel, self.swipes) = (wheel, swipes) }
    }

    public struct Swipes: Equatable, Sendable {
        var pace: Pace, isInverted: Bool, lines: Int
        public init(pace: Pace, isInverted: Bool, lines: Int) { (self.pace, self.isInverted, self.lines) = (pace, isInverted, lines) }
    }

    public var wish: Wish {
        get { state.withLock { $0.wish } }
        set { state.withLock { $0.wish = newValue } }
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
                let isWanted = me.map { Unmanaged<WheelTap>.fromOpaque($0).takeUnretainedValue().handle(type, event) } ?? true
                return isWanted ? Unmanaged.passUnretained(event) : nil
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

    /// Whether the program in front shall see this event.
    private func handle(_ type: CGEventType, _ event: CGEvent) -> Bool {
        // macOS turns a tap off when it once answered too slowly, for example while the Mac was asleep.
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap = state.withLockUnchecked({ $0.tap }) { CGEvent.tapEnable(tap: tap, enable: true) }
            return true
        }
        return handle(event, at: ProcessInfo.processInfo.systemUptime)
    }

    func handle(_ event: CGEvent, at time: Double) -> Bool {
        state.withLockUnchecked { state in
            if event.getIntegerValueField(.scrollWheelEventIsContinuous) == 0 {
                if let feel = state.wish.wheel { Wheel.correct(event, feel) }
                return true
            }
            guard let swipes = state.wish.swipes else { return true }
            return state.trackpad.correct(event, pace: swipes.pace, isInverted: swipes.isInverted, lines: swipes.lines, at: time)
        }
    }
}
