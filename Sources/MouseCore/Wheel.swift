import CoreGraphics

/// Lets the wheel of a mouse turn as on Windows, by changing one event of macOS.
///
/// macOS counts a slow notch as a tenth of a line and a fast one as ten lines. A game that waits for a whole line needs many slow
/// notches for one item, and others skip some with a fast one. The wheel also follows "Natural scrolling", which is
/// meant for trackpads, so forward is backward. Here each notch is the same, and forward is up.
public enum Wheel {
    /// How the wheel feels in games, or in all other programs.
    public struct Feel: Equatable, Sendable {
        /// How far a notch goes, in lines. Many games take each line for a notch.
        public var lines: Int
        /// Whether forward is down.
        public var isInverted: Bool
        /// Whether Shift turns the wheel sideways, as on every Mac. A player who runs could then not change the item.
        public var shiftTurns: Bool

        public init(lines: Int, isInverted: Bool = false, shiftTurns: Bool = true) {
            (self.lines, self.isInverted, self.shiftTurns) = (lines, isInverted, shiftTurns)
        }
    }

    /// Where macOS keeps what NSEvent calls `isDirectionInvertedFromDevice`.
    static let inverted = CGEventField(rawValue: 137)!

    /// Trackpads and Apple's Magic Mouse count in pixels, not in notches, and stay as they are.
    @discardableResult
    static func correct(_ event: CGEvent, _ feel: Feel) -> Bool {
        guard event.type == .scrollWheel, event.getIntegerValueField(.scrollWheelEventIsContinuous) == 0 else { return false }
        let notch = Int64(event.getIntegerValueField(inverted) == 0 ? feel.lines : -feel.lines)
        func way(_ axis: CGEventField) -> Int64 {
            let way = event.getDoubleValueField(axis)
            return way > 0 ? notch : way < 0 ? -notch : 0
        }
        let up = way(.scrollWheelEventFixedPtDeltaAxis1), left = way(.scrollWheelEventFixedPtDeltaAxis2)
        guard up != 0 || left != 0 else { return false }
        // macOS changes the other numbers for the same way along with these.
        event.setIntegerValueField(.scrollWheelEventDeltaAxis1, value: feel.isInverted ? -up : up)
        event.setIntegerValueField(.scrollWheelEventDeltaAxis2, value: left)
        event.setIntegerValueField(inverted, value: 0)  // or a program that corrects it, too, such as a game in Ironveil, would turn it around again
        // Each app turns the wheel sideways by itself when it sees Shift here. A game knows from the keyboard that Shift is held.
        if !feel.shiftTurns { event.flags.remove(.maskShift) }
        return true
    }
}
