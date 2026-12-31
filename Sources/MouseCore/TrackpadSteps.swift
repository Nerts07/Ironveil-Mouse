import CoreGraphics

/// Turns swipes on a trackpad into notches of a wheel, for games.
///
/// macOS sends up to 120 small movements a second, faster ones enlarged, and goes on for a while after the fingers are gone. Many games
/// take each of them for a notch, so one swipe runs through all items. Here it is like holding a key: a short swipe is one step, and a
/// longer one goes on after a moment, always at the same pace, however fast the fingers are.
///
/// It only calculates. All times are seconds, and all ways are points on the display. Ironveil has the same for Windows games, in
/// common/trackpad_steps.h.
struct TrackpadSteps {
    var pace = Pace.normal

    /// Before the first step, and since the last one, forwards and backwards.
    private var up = 0.0, right = 0.0, on = 0.0, back = 0.0
    private var movedAt = -1.0, steppedAt = 0.0
    private var direction = 0, steps = 0, isSideways = false

    /// A finger that only rests trembles a little.
    private static let start = 10.0
    /// Who rests and goes on wants the next step at once.
    private static let pause = 0.3

    init(pace: Pace = .normal) { self.pace = pace }

    /// The fingers were put down, or are gone.
    mutating func reset() { self = TrackpadSteps(pace: pace) }

    /// The fingers moved. The answer is 1 for a notch forward, -1 for one back, or 0. To the right is back, because that is the next item.
    mutating func move(up: Double, right: Double, at time: Double) -> Int {
        if time - movedAt > Self.pause { reset() }
        movedAt = time
        guard direction != 0 else {
            self.up += up
            self.right += right
            let sideways = abs(self.right) > abs(self.up), way = sideways ? -self.right : self.up
            guard abs(way) >= Self.start else { return 0 }
            isSideways = sideways
            return step(way > 0 ? 1 : -1, at: time)
        }
        // The first way counts for the whole swipe. Nobody swipes quite straight.
        let way = (isSideways ? -right : up) * Double(direction)
        if way < 0 {
            back -= way
            // One step too far, and back again: that must not wait.
            return back >= Self.start ? step(-direction, at: time) : 0
        }
        back = 0
        on = min(on + way, pace.distance)
        guard on >= pace.distance, time - steppedAt >= (steps == 1 ? pace.first : pace.next) else { return 0 }
        return step(direction, at: time)
    }

    private mutating func step(_ direction: Int, at time: Double) -> Int {
        steps = direction == self.direction ? steps + 1 : 1
        (self.direction, steppedAt, on, back) = (direction, time, 0, 0)
        return direction
    }
}

/// How soon a longer swipe goes on.
public enum Pace: Int, CaseIterable, Sendable {
    case slow, normal, fast

    public var name: String { switch self { case .slow: "Slow"; case .normal: "Normal"; case .fast: "Fast" } }

    /// Seconds from the first step to the second one, so that a short swipe stays one step.
    var first: Double { switch self { case .slow: 0.34; case .normal: 0.25; case .fast: 0.17 } }
    /// From each further one to the next.
    var next: Double { switch self { case .slow: 0.20; case .normal: 0.12; case .fast: 0.07 } }
    /// The fingers have to go on so far for another step.
    var distance: Double { switch self { case .slow: 36; case .normal: 24; case .fast: 14 } }
}

/// Swipes for the game in front. Apple's Magic Mouse scrolls in the same way.
struct Trackpad {
    private var steps = TrackpadSteps()

    /// Changes one event of macOS into a notch. Returns false when the game shall not see it, because the fingers have not made a step.
    mutating func correct(_ event: CGEvent, pace: Pace, isInverted: Bool, lines: Int, at time: Double) -> Bool {
        // macOS lets a page roll on after the fingers are gone. A game would run on through its items.
        guard event.getIntegerValueField(.scrollWheelEventMomentumPhase) == 0 else { return false }
        // 2 goes on. All others are a beginning or an end.
        if ![0, 2].contains(event.getIntegerValueField(.scrollWheelEventScrollPhase)) { steps.reset() }
        steps.pace = pace
        // With "Natural scrolling", the page follows the fingers, and points count from the top left.
        let way = event.getIntegerValueField(Wheel.inverted) == 0 ? 1.0 : -1.0
        let step = steps.move(
            up: way * event.getDoubleValueField(.scrollWheelEventPointDeltaAxis1), right: -way * event.getDoubleValueField(.scrollWheelEventPointDeltaAxis2), at: time)
        guard step != 0 else { return false }
        event.setIntegerValueField(.scrollWheelEventIsContinuous, value: 0)
        event.setIntegerValueField(.scrollWheelEventScrollPhase, value: 0)
        event.setIntegerValueField(.scrollWheelEventDeltaAxis1, value: Int64((isInverted ? -step : step) * lines))
        event.setIntegerValueField(.scrollWheelEventDeltaAxis2, value: 0)
        event.setIntegerValueField(Wheel.inverted, value: 0)
        event.flags.remove(.maskShift)  // or the game would get it sideways
        return true
    }
}
