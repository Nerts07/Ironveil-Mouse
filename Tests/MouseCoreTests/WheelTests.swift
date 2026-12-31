import AppKit
import Testing
@testable import MouseCore

struct WheelTests {
    private let game = Wheel.Feel(lines: 1, shiftTurns: false), page = Wheel.Feel(lines: 3)

    /// As macOS makes it: a part of a line for a slow notch, and many lines for a fast one.
    private func event(_ up: Double, _ left: Double = 0, natural: Bool = false, shift: Bool = false, pixels: Bool = false) throws -> CGEvent {
        let event = try #require(CGEvent(scrollWheelEvent2Source: nil, units: pixels ? .pixel : .line, wheelCount: 2, wheel1: Int32(up), wheel2: Int32(left), wheel3: 0))
        if !pixels {
            event.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1, value: up)
            event.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis2, value: left)
        }
        event.setIntegerValueField(Wheel.inverted, value: natural ? 1 : 0)
        event.flags = shift ? .maskShift : []
        return event
    }

    /// What a program reads.
    private func seen(_ event: CGEvent) throws -> (up: Double, left: Double) {
        let event = try #require(NSEvent(cgEvent: event))
        return (event.scrollingDeltaY, event.scrollingDeltaX)
    }

    @Test(arguments: [0.1, 1, 3, 10]) func everyNotchIsTheSame(_ speed: Double) throws {
        for natural in [false, true] {
            // With natural scrolling, macOS turns the way around before anybody sees it.
            let forward = try event(natural ? -speed : speed, natural: natural), back = try event(natural ? speed : -speed, natural: natural)
            #expect(Wheel.correct(forward, game) && Wheel.correct(back, game))
            #expect(try seen(forward) == (1, 0) && seen(back) == (-1, 0))
            #expect(try NSEvent(cgEvent: forward)?.isDirectionInvertedFromDevice == false)
        }
        let text = try event(speed)
        Wheel.correct(text, page)
        #expect(try seen(text) == (3, 0))
    }

    /// Many games add up what they get and change the item with each whole line.
    @Test func eachNotchIsOneItem() throws {
        func items(_ notches: [CGEvent]) throws -> Int {
            var sum = 0.0, items = 0
            for notch in notches {
                sum += try seen(notch).up
                let whole = sum.rounded(.towardZero)
                if whole != 0 { (sum, items) = (sum - whole, items + (whole > 0 ? 1 : -1)) }
            }
            return items
        }
        let slow = try (0..<9).map { _ in try event(0.1) }
        #expect(try items(slow) == 0)  // the trouble
        for notch in slow { Wheel.correct(notch, game) }
        #expect(try items(slow) == 9)
    }

    @Test func shiftOnlyTurnsTheWheelSidewaysOnTheDesktop() throws {
        #expect(try seen(event(1, shift: true)) == (0, 1))
        let item = try event(1, shift: true), text = try event(1, shift: true)
        Wheel.correct(item, game)
        Wheel.correct(text, page)
        #expect(try seen(item) == (1, 0) && seen(text) == (0, 3))
    }

    /// The player's own choice, whatever "Natural scrolling" says. A wheel that is pushed to the side stays as it is.
    @Test(arguments: [false, true]) func canBeInverted(_ natural: Bool) throws {
        let inverted = Wheel.Feel(lines: 2, isInverted: true), forward = try event(natural ? -1 : 1, natural: natural), aside = try event(0, 1)
        Wheel.correct(forward, inverted)
        Wheel.correct(aside, inverted)
        #expect(try seen(forward) == (-2, 0) && seen(aside) == (0, 2))
    }

    @Test func leavesTrackpadsAlone() throws {
        let trackpad = try event(37, natural: true, pixels: true), before = try seen(trackpad)
        #expect(!Wheel.correct(trackpad, page))
        #expect(try seen(trackpad) == before && NSEvent(cgEvent: trackpad)?.isDirectionInvertedFromDevice == true)
    }

    @Test func knowsGames() {
        func isGame(_ path: String, _ info: [String: Any] = [:]) -> Bool { GameFinder.isGame(program: URL(filePath: path), info: info) }
        #expect(isGame("/Users/a/Library/Application Support/launcher/runtime/jre.bundle/Contents/Home/bin/java"))
        #expect(isGame("/Applications/X.app/Contents/MacOS/X", ["LSApplicationCategoryType": "public.app-category.action-games"]))
        #expect(isGame("/Applications/X.app/Contents/MacOS/X", ["LSSupportsGameMode": true]))
        #expect(isGame("/Users/a/Library/Application Support/Steam/steamapps/common/Y/Y.app/Contents/MacOS/Y"))
        #expect(isGame("/Users/a/Library/Application Support/Ironveil/names/w/Half-Life.app/Contents/MacOS/wine"))
        #expect(!isGame("/Applications/Safari.app/Contents/MacOS/Safari", ["LSApplicationCategoryType": "public.app-category.productivity"]))
        #expect(!GameFinder.isGame(program: nil))
    }
}
