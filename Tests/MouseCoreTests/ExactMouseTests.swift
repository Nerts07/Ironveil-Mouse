import Foundation
import Testing
@testable import MouseCore

@MainActor
struct ExactMouseTests {
    final class FakeMouse: Mouse {
        let id: UInt64, isOrdinary: Bool
        var acceleration = 45056
        init(_ id: UInt64, isOrdinary: Bool = true) { (self.id, self.isOrdinary) = (id, isOrdinary) }
        func set(acceleration: Int) { self.acceleration = acceleration }
    }

    final class Desk {
        var mice: [FakeMouse] = []
        var speed = 45056
        let name = "ironveil-tests-\(UUID().uuidString)"
        var defaults: UserDefaults { UserDefaults(suiteName: name)! }
        deinit { UserDefaults.standard.removePersistentDomain(forName: name) }

        @MainActor func program() -> ExactMouse { ExactMouse(defaults: defaults, mice: { self.mice }, userSpeed: { self.speed }) }
    }

    @Test func changesPlainMiceOnlyWhileItIsOn() {
        let desk = Desk(), mouse = FakeMouse(1), trackpad = FakeMouse(2, isOrdinary: false)
        desk.mice = [mouse, trackpad]
        let program = desk.program()
        program.set(isOn: true)
        #expect(mouse.acceleration == -65536 && trackpad.acceleration == 45056)
        // The player has chosen another speed in System Settings meanwhile.
        desk.speed = 65536
        program.set(isOn: false)
        #expect(mouse.acceleration == 65536 && trackpad.acceleration == 45056)
    }

    @Test func alsoChangesAMouseThatComesLater() {
        let desk = Desk(), program = desk.program()
        program.set(isOn: true)
        let mouse = FakeMouse(3)
        desk.mice = [mouse]
        program.apply()
        #expect(mouse.acceleration == -65536)
        program.set(isOn: false)
        #expect(mouse.acceleration == 45056)
        program.apply()  // a late word about the mouse changes nothing any more
        #expect(mouse.acceleration == 45056)
    }

    @Test func theNextStartTakesBackWhatACrashLeft() {
        let desk = Desk(), mouse = FakeMouse(4), other = FakeMouse(5)
        desk.mice = [mouse]
        desk.program().set(isOn: true)
        other.acceleration = 1234  // of another program for mice
        desk.mice = [mouse, other]
        desk.program().set(isOn: false)
        #expect(mouse.acceleration == 45056 && other.acceleration == 1234)
        mouse.acceleration = 1234
        desk.program().set(isOn: false)  // nothing is left to take back
        #expect(mouse.acceleration == 1234)
    }

    /// A wireless mouse gets a new number each time it wakes up, and this runs for weeks.
    @Test func forgetsMiceThatAreGone() {
        let desk = Desk(), program = desk.program()
        for id in 1...50 {
            desk.mice = [FakeMouse(UInt64(id))]
            program.set(isOn: true)
        }
        #expect(desk.defaults.array(forKey: "miceWithExactSteps") as? [UInt64] == [50])
    }

    /// With the devices of this Mac, and only by reading. It crashed here once, because the connection to macOS was gone already.
    @Test func devicesOutliveTheListTheyCameFrom() {
        for _ in 0..<50 {
            let mice = SystemMouse.all()
            #expect(mice.filter(\.isOrdinary).count <= mice.count)
        }
    }

    @Test func leavesTrackpadsAndMiceOfAppleAlone() {
        #expect(SystemMouse.isOrdinary(isBuiltIn: false, vendor: 0x046D, acceleration: "HIDMouseAcceleration"))
        #expect(SystemMouse.isOrdinary(isBuiltIn: false, vendor: 0x1532, acceleration: nil))
        #expect(!SystemMouse.isOrdinary(isBuiltIn: true, vendor: 0, acceleration: "HIDTrackpadAcceleration"))
        #expect(!SystemMouse.isOrdinary(isBuiltIn: false, vendor: 0x05AC, acceleration: "HIDMouseAcceleration"))
        #expect(!SystemMouse.isOrdinary(isBuiltIn: false, vendor: 0x004C, acceleration: "HIDMouseAcceleration"))
        #expect(!SystemMouse.isOrdinary(isBuiltIn: false, vendor: 0x046D, acceleration: "HIDTrackpadAcceleration"))
        #expect(SystemMouse.fixed(0.6875) == 45056)
    }
}
