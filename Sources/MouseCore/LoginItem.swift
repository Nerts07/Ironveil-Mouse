import Foundation
import ServiceManagement

/// Opens this app when the player logs in.
///
/// macOS has a way for that, `SMAppService`. It remembers how an app was signed when it saw it first, and refuses another one with the
/// same identifier for good, as after a copy that somebody built on their own. Then a small file in LaunchAgents does the same.
@MainActor
public struct LoginItem {
    /// What the player's words `open … --args` tell the app, so that it opens without its window.
    public static let word = "--login"

    protocol Service {
        var status: SMAppService.Status { get }
        func register() throws
        func unregister() throws
    }

    let service: any Service
    let app: URL
    /// The file for the second way.
    let agent: URL

    init(service: any Service, app: URL, agents: URL) {
        (self.service, self.app, agent) = (service, app, agents.appending(path: "app.ironveil.mouse.login.plist"))
    }

    public init() {
        self.init(service: SMAppService.mainApp, app: Bundle.main.bundleURL, agents: .libraryDirectory.appending(path: "LaunchAgents"))
    }

    private var hasAgent: Bool { FileManager.default.fileExists(atPath: agent.path) }

    public var isOn: Bool { hasAgent || service.status == .enabled || waitsForPlayer }

    /// Whether the player has turned it off in System Settings, where only they can turn it on again.
    public var waitsForPlayer: Bool { !hasAgent && service.status == .requiresApproval }

    public func set(_ isOn: Bool) throws {
        if isOn {
            do { try service.register() } catch { return try writeAgent() }
            removeAgent()  // never twice
        } else {
            removeAgent()
            if [.enabled, .requiresApproval].contains(service.status) { try service.unregister() }
        }
    }

    /// At each start: the player may have moved the app, and macOS may take it by now.
    public func refresh() { if hasAgent { try? set(true) } }

    private func writeAgent() throws {
        let job: [String: Any] = [
            "Label": agent.deletingPathExtension().lastPathComponent, "RunAtLoad": true, "LimitLoadToSessionType": "Aqua",
            "ProgramArguments": ["/usr/bin/open", "-g", app.path, "--args", Self.word], "AssociatedBundleIdentifiers": "app.ironveil.mouse",
        ]
        try FileManager.default.createDirectory(at: agent.deletingLastPathComponent(), withIntermediateDirectories: true)
        try PropertyListSerialization.data(fromPropertyList: job, format: .xml, options: 0).write(to: agent, options: .atomic)
    }

    private func removeAgent() { try? FileManager.default.removeItem(at: agent) }
}

extension SMAppService: LoginItem.Service {}
