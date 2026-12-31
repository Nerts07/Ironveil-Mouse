import AppKit
import ApplicationServices
import MouseCore
import Observation
import ServiceManagement

/// What the player wants, and what is on right now. Everything here runs on the main thread.
@MainActor @Observable
final class MouseModel {
    struct FrontApp: Equatable {
        let name: String, key: String
        /// What `GameFinder` thinks about it.
        let looksLikeGame: Bool
        /// Whether Ironveil itself makes steps of the swipes in it, with its own settings.
        let hasOwnSwipes: Bool
    }

    enum Movement: String, CaseIterable {
        case off, games, always
        var name: String { switch self { case .off: "Off"; case .games: "In games"; case .always: "Always" } }
    }

    var movement = Movement(rawValue: saved("movement", "")) ?? .always { didSet { save(movement.rawValue, "movement") } }
    var steadyWheel = saved("steadyWheel", true) { didSet { save(steadyWheel, "steadyWheel") } }
    var linesInGames = saved("linesInGames", 1) { didSet { save(linesInGames, "linesInGames") } }
    var linesInApps = saved("lines", 3) { didSet { save(linesInApps, "lines") } }
    var invertsInGames = saved("invertsInGames", false) { didSet { save(invertsInGames, "invertsInGames") } }
    var invertsInApps = saved("invertsInApps", false) { didSet { save(invertsInApps, "invertsInApps") } }
    var shiftWorksInGames = saved("shiftWorksInGames", true) { didSet { save(shiftWorksInGames, "shiftWorksInGames") } }
    /// Whether a swipe on the trackpad is one step in games.
    var trackpadSteps = saved("trackpadSteps", true) { didSet { save(trackpadSteps, "trackpadSteps") } }
    var trackpadPace = Pace(rawValue: saved("trackpadPace", Pace.normal.rawValue)) ?? .normal { didSet { save(trackpadPace.rawValue, "trackpadPace") } }
    var invertsTrackpad = saved("invertsTrackpad", false) { didSet { save(invertsTrackpad, "invertsTrackpad") } }
    /// Whether the field for trying shows what a game gets.
    var triesAsGame = true { didSet { apply() } }
    /// Where the player knows better than `GameFinder`, by the path or identifier of the program.
    private var decided = saved("games", [String: Bool]()) { didSet { save(decided, "games") } }

    /// Whether macOS lets this app correct the wheel.
    private(set) var isAllowed = false
    /// The last program in front that is not this one.
    private(set) var front: FrontApp?
    /// What macOS says now, so that the switch never shows a wish that was not fulfilled.
    private var isLoginItem = LoginItem().isOn
    private(set) var loginNote: String?
    var opensAtLogin: Bool {
        get { isLoginItem }
        set { changeLogin(newValue) }
    }

    /// Whether a newer version may come without a question.
    var updatesItself = saved("updatesItself", true) {
        didSet {
            save(updatesItself, "updatesItself")
            if updatesItself { lookForUpdate() }
        }
    }
    private(set) var update: Release?
    private(set) var isUpdating = false
    /// What the last look for an update said, for the player.
    private(set) var updateNote: String?
    let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
    /// Without a certificate, macOS forgets the permission with each new version. Then it never comes without a question.
    var updateKeepsPermission: Bool { updater?.keepsPermission ?? true }

    @ObservationIgnored private let updater = Updater()
    @ObservationIgnored private var updates: Task<Void, Never>?
    /// A version that could not be installed. It is not tried again without the player.
    @ObservationIgnored private var refused: AppVersion?
    @ObservationIgnored private let mouse = ExactMouse()
    @ObservationIgnored private let wheel = WheelTap()
    @ObservationIgnored private var watch: [NSObjectProtocol] = []
    @ObservationIgnored private var waiting: Task<Void, Never>?

    func start() {
        let center = NSWorkspace.shared.notificationCenter
        watch = [NSWorkspace.didActivateApplicationNotification, NSWorkspace.didWakeNotification].map { name in
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.lookAtFront() } }
        }
        lookAtFront()
        waitForPermission()
        LoginItem().refresh()
        isLoginItem = LoginItem().isOn
        updates = Task { [weak self] in
            while !Task.isCancelled {
                await self?.look()
                // Soon again when it only waits for the end of a game.
                try? await Task.sleep(for: .seconds(self?.waitsForQuiet == true ? 600 : 6 * 3600))
            }
        }
    }

    /// Leaves the mouse as macOS has it.
    func stop() {
        waiting?.cancel()
        updates?.cancel()
        watch.forEach(NSWorkspace.shared.notificationCenter.removeObserver)
        wheel.stop()
        mouse.set(isOn: false)
    }

    /// Whether something is wanted that needs the permission.
    var needsPermission: Bool { (steadyWheel || trackpadSteps) && !isAllowed }

    var frontIsGame: Bool {
        get { front.map { decided[$0.key] ?? $0.looksLikeGame } ?? false }
        set {
            guard let front else { return }
            decided[front.key] = newValue == front.looksLikeGame ? nil : newValue
        }
    }

    /// Opens the list in System Settings. macOS has a question of its own for this, but shows it only when it likes to: not for a
    /// program without a certificate, and not after it was asked before.
    func openPermissionList() {
        _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)  // may put this app into the list
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_Accessibility")!)
        waitForPermission()
    }

    func showInFinder() { NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL]) }

    // MARK: Updates

    /// Because the player asks. Every six hours, it looks by itself.
    func lookForUpdate() { Task { await look(asked: true) } }

    private func look(asked: Bool = false) async {
        guard let updater, !isUpdating else { return }
        do {
            update = try await updater.newest()
            updateNote = update == nil ? "Version \(version) is the newest." : nil
        } catch {
            if asked { updateNote = "GitHub did not answer. Try again later." }  // otherwise it just looks again later
            return
        }
        // Never in the middle of a game, because the wheel rests for a moment.
        if waitsForQuiet, !frontIsGame { installUpdate() }
    }

    /// Whether there is a version that may come without a question.
    private var waitsForQuiet: Bool { updatesItself && updateKeepsPermission && update != nil && update?.version != refused }

    func installUpdate() {
        guard let updater, let update, !isUpdating else { return }
        isUpdating = true
        Task {
            do {
                try await updater.install(update)
                try updater.restart()
                // The new one stays in the menu bar when nobody was looking at the window.
                UserDefaults.standard.set(!NSApp.windows.contains { $0.isVisible && $0.styleMask.contains(.titled) }, forKey: "opensQuietly")
                NSApp.terminate(nil)
            } catch {
                isUpdating = false
                refused = update.version
                updateNote = error.localizedDescription
            }
        }
    }

    // MARK: Inside

    private func save(_ value: Any, _ key: String) {
        UserDefaults.standard.set(value, forKey: key)
        apply()
    }

    private func lookAtFront() {
        if let app = NSWorkspace.shared.frontmostApplication, app != .current {
            let program = app.executableURL
            let info = app.bundleURL.flatMap { Bundle(url: $0)?.infoDictionary } ?? [:]
            front = FrontApp(
                name: app.localizedName ?? "This app", key: app.bundleIdentifier ?? program?.path ?? "",
                looksLikeGame: GameFinder.isGame(program: program, info: info), hasOwnSwipes: GameFinder.isWindowsGameOfIronveil(program))
        }
        apply()
    }

    private func apply() {
        let isMine = NSWorkspace.shared.frontmostApplication == .current, inGame = isMine ? triesAsGame : frontIsGame
        // Again each time, because Ironveil or macOS may have changed the mouse meanwhile.
        let isExact = movement == .always || movement == .games && frontIsGame && !isMine
        if isExact || mouse.isOn { mouse.set(isOn: isExact) }
        let feel: Wheel.Feel = inGame
            ? .init(lines: linesInGames, isInverted: invertsInGames, shiftTurns: !shiftWorksInGames)
            : .init(lines: linesInApps, isInverted: invertsInApps)
        let swipes = trackpadSteps && inGame && (isMine || front?.hasOwnSwipes != true)
        wheel.wish = .init(wheel: steadyWheel ? feel : nil, swipes: swipes ? .init(pace: trackpadPace, isInverted: invertsTrackpad, lines: linesInGames) : nil)
        if (steadyWheel || trackpadSteps) && isAllowed { isAllowed = wheel.start() } else { wheel.stop() }
    }

    /// macOS does not say when the player has allowed it, or has taken it back. So this looks now and then.
    private func waitForPermission() {
        waiting?.cancel()
        waiting = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                let allowed = AXIsProcessTrusted()
                if allowed != isAllowed {
                    isAllowed = allowed
                    apply()
                }
                try? await Task.sleep(for: .seconds(allowed ? 10 : 1))
            }
        }
    }

    private func changeLogin(_ isOn: Bool) {
        let item = LoginItem()
        do {
            try item.set(isOn)
            loginNote = nil
        } catch {
            loginNote = error.localizedDescription
        }
        isLoginItem = item.isOn
        guard isOn, item.waitsForPlayer else { return }
        loginNote = "Turn it on in System Settings, General, Login Items."
        SMAppService.openSystemSettingsLoginItems()
    }

    private static func saved<Value>(_ key: String, _ usual: Value) -> Value { UserDefaults.standard.object(forKey: key) as? Value ?? usual }
}
