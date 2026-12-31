import Foundation

/// Lets every step of a mouse move the pointer by exactly one point, as Windows does with its usual settings.
///
/// macOS multiplies each step by the "Tracking speed" of its settings, and with "Pointer acceleration" also by how fast the hand is.
/// So the same way of the hand never turns a camera by the same angle. With acceleration off and a usual speed, a step counts as
/// 0.69, and the small steps of a careful hand come out uneven. A negative number for the acceleration lets macOS leave the steps
/// of a mouse alone. This is Apple's own way, right behind the mouse, and it needs no permission.
///
/// It is for the whole Mac and stays until the mouse is unplugged or the Mac restarts, so whoever turns it on has to take it back.
@MainActor
public final class ExactMouse {
    /// Leaves each step alone.
    static let exact = -65536
    private static let note = "miceWithExactSteps"

    private let mice: () -> [any Mouse]
    private let userSpeed: () -> Int
    private let defaults: UserDefaults
    private var arrivals: MouseArrivals?

    public private(set) var isOn = false

    public convenience init(defaults: UserDefaults = .standard) {
        self.init(defaults: defaults, mice: SystemMouse.all, userSpeed: SystemMouse.userSpeed)
    }

    init(defaults: UserDefaults, mice: @escaping () -> [any Mouse], userSpeed: @escaping () -> Int) {
        (self.defaults, self.mice, self.userSpeed) = (defaults, mice, userSpeed)
    }

    /// Turning it off also helps a mouse that a crash left behind: the note about it outlives this program.
    public func set(isOn: Bool) {
        self.isOn = isOn
        if isOn {
            // A wireless mouse comes back as a new one each time it wakes up, and macOS then gives it the usual speed.
            if arrivals == nil { arrivals = MouseArrivals { [weak self] in self?.apply() } }
            apply()
        } else {
            arrivals?.stop()
            arrivals = nil
            takeBack()
        }
    }

    /// Does no harm when it was done before. macOS does not tell what a mouse has now, so this does not ask.
    func apply() {
        guard isOn else { return }
        let mice = mice().filter(\.isOrdinary)
        // A mouse that is gone took its change with it, and a wireless one comes back under a new number each time.
        var changed = noted.intersection(mice.map(\.id))
        for mouse in mice {
            changed.insert(mouse.id)
            defaults.set(Array(changed), forKey: Self.note)  // before the change, in case of a crash
            mouse.set(acceleration: Self.exact)
        }
    }

    private func takeBack() {
        let changed = noted
        guard !changed.isEmpty else { return }
        let speed = userSpeed()
        for mouse in mice() where changed.contains(mouse.id) { mouse.set(acceleration: speed) }
        defaults.removeObject(forKey: Self.note)
    }

    private var noted: Set<UInt64> { Set(defaults.array(forKey: Self.note) as? [UInt64] ?? []) }
}

/// One mouse that is connected to this Mac.
protocol Mouse {
    var id: UInt64 { get }
    /// Whether it is a plain mouse. Trackpads and Apple's own mice are made for the way of macOS and stay as they are.
    var isOrdinary: Bool { get }
    /// In macOS's own unit, 65536 for 1.
    func set(acceleration: Int)
}
