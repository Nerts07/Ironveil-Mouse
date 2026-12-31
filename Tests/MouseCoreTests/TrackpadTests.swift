import AppKit
import Testing
@testable import MouseCore

struct TrackpadTests {
    /// The fingers of a player: slow, fast and slow again, as in a real swipe. Counts the steps up and down.
    private struct Player {
        var steps = TrackpadSteps()
        var now = 1.0, up = 0, down = 0

        mutating func move(_ y: Double, _ x: Double = 0) {
            let step = steps.move(up: y, right: x, at: now)
            if step > 0 { up += 1 } else if step < 0 { down += 1 }
            now += 1.0 / 120
        }

        mutating func swipe(_ seconds: Double, _ points: Double, side: Double = 0) {
            steps.reset()
            let events = max(3, Int(seconds * 120)), parts = (0..<events).map { sin(.pi * (Double($0) + 0.5) / Double(events)) }, sum = parts.reduce(0, +)
            for part in parts { move(points * part / sum, side * part / sum) }
            now += 0.15  // the hand goes back
        }
    }

    @Test(arguments: Pace.allCases, [30.0, 200, 1500]) func aShortSwipeIsOneStep(_ pace: Pace, _ points: Double) {
        var player = Player(steps: TrackpadSteps(pace: pace))
        for _ in 0..<5 { player.swipe(0.14, points) }
        for _ in 0..<4 { player.swipe(0.14, -points) }
        #expect(player.up == 5 && player.down == 4)
    }

    @Test func aLongOneGoesOnAtTheSamePace() {
        var quiet = Player(), fast = Player()
        quiet.swipe(1.2, 900)
        fast.swipe(1.2, 6000)
        #expect((7...10).contains(quiet.up) && abs(quiet.up - fast.up) <= 1 && quiet.down + fast.down == 0)
    }

    @Test func knowsOtherMovesOfTheFingers() {
        var rest = Player(), sideways = Player(), back = Player()
        for i in 0..<240 { rest.move(i % 2 == 0 ? 3 : -3, i % 3 == 0 ? -2 : 1) }
        #expect(rest.up + rest.down == 0)
        sideways.swipe(0.14, 0, side: 200)
        sideways.swipe(0.14, 0, side: -200)
        #expect(sideways.down == 1 && sideways.up == 1)
        for _ in 0..<10 { back.move(20) }
        let turned = back.now
        while back.down == 0, back.now < turned + 1 { back.move(-6) }
        #expect(back.up == 1 && back.down == 1 && back.now - turned < 0.03)  // without lifting them, at once
    }

    // MARK: With events of macOS

    /// A swipe as a trackpad sends it with "Natural scrolling", and half a second in which a page would roll on. `up` and `right`: the fingers.
    private func swipe(_ tap: WheelTap, up: Double = 0, right: Double = 0, events: Int = 14) throws -> [NSEvent] {
        try (0..<(events + 60)).compactMap { i in
            // The page follows the fingers: up is a negative number, and to the right a positive one.
            let event = try #require(CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2, wheel1: Int32(-up * 40), wheel2: Int32(right * 40), wheel3: 0))
            event.setIntegerValueField(Wheel.inverted, value: 1)
            event.setIntegerValueField(i < events ? .scrollWheelEventScrollPhase : .scrollWheelEventMomentumPhase, value: i == 0 || i == events ? 1 : 2)
            return tap.handle(event, at: 5 + Double(i) / 120) ? NSEvent(cgEvent: event) : nil
        }
    }

    @Test func aGameGetsNotches() throws {
        let tap = WheelTap()
        func notches(_ events: [NSEvent]) -> [Double] { events.map { Double($0.scrollingDeltaY) } }
        for (inverted, sign) in [(false, 1.0), (true, -1.0)] {
            tap.wish = .init(swipes: .init(pace: .normal, isInverted: inverted, lines: 1))
            #expect(try notches(swipe(tap, up: 1)) == [sign] && notches(swipe(tap, up: -1)) == [-sign])
            #expect(try notches(swipe(tap, right: 1)) == [-sign] && notches(swipe(tap, right: -1)) == [sign])
        }
        let long = try swipe(tap, up: 1, events: 120)
        #expect(long.count == 7 && long.allSatisfy { !$0.hasPreciseScrollingDeltas && $0.scrollingDeltaX == 0 && !$0.isDirectionInvertedFromDevice })
    }

    @Test func otherProgramsGetTheTrackpadAsItIs() throws {
        let tap = WheelTap()
        tap.wish = .init(wheel: .init(lines: 3))
        let events = try swipe(tap, up: 1)
        #expect(events.count == 74 && events.allSatisfy { $0.hasPreciseScrollingDeltas && $0.scrollingDeltaY == -40 })
        // And the wheel stays as it is when only swipes are wanted.
        tap.wish = .init(swipes: .init(pace: .fast, isInverted: false, lines: 1))
        let wheel = try #require(CGEvent(scrollWheelEvent2Source: nil, units: .line, wheelCount: 1, wheel1: 7, wheel2: 0, wheel3: 0))
        #expect(tap.handle(wheel, at: 1) && NSEvent(cgEvent: wheel)?.scrollingDeltaY == 7)
    }

    @Test func knowsTheGamesInIronveil() throws {
        let scratch = try UpdaterTests.Scratch(), library = scratch.url.appending(path: "library.mac.json")
        let app = scratch.url.appending(path: "My Game.app"), program = app.appending(path: "Contents/MacOS/game")
        #expect(!GameFinder.isGame(program: program, library: library))
        try JSONSerialization.data(withJSONObject: ["version": 3, "games": [["executable": app.absoluteString, "name": "My Game"]]]).write(to: library)
        #expect(GameFinder.isGame(program: program, library: library))
        #expect(!GameFinder.isGame(program: scratch.url.appending(path: "My Game.app.other/Contents/MacOS/x.app/y"), library: library))
        #expect(GameFinder.isWindowsGameOfIronveil(URL(filePath: "/Users/a/Library/Application Support/Ironveil/names/w/Half-Life.app/Contents/MacOS/wine")))
        #expect(!GameFinder.isWindowsGameOfIronveil(program))
    }
}
