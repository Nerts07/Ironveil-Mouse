import Foundation
import ServiceManagement
import Testing
@testable import MouseCore

@MainActor
struct LoginItemTests {
    final class FakeService: LoginItem.Service {
        var status = SMAppService.Status.notRegistered
        var refuses = false
        func register() throws {
            if refuses { throw CocoaError(.featureUnsupported) }
            status = .enabled
        }
        func unregister() throws { status = .notRegistered }
    }

    private func item(_ service: FakeService, app: String = "/Applications/A.app", in folder: URL) -> LoginItem {
        LoginItem(service: service, app: URL(filePath: app), agents: folder.appending(path: "LaunchAgents"))
    }

    private func command(_ item: LoginItem) throws -> [String] {
        let job = try PropertyListSerialization.propertyList(from: Data(contentsOf: item.agent), format: nil) as? [String: Any]
        return try #require(job?["ProgramArguments"] as? [String])
    }

    @Test func takesTheWayOfMacOSWhenItWorks() throws {
        let scratch = try UpdaterTests.Scratch(), service = FakeService(), item = item(service, in: scratch.url)
        try item.set(true)
        #expect(item.isOn && service.status == .enabled && !FileManager.default.fileExists(atPath: item.agent.path))
        try item.set(false)
        #expect(!item.isOn && service.status == .notRegistered)
        service.status = .requiresApproval
        #expect(item.isOn && item.waitsForPlayer)
    }

    @Test func helpsItselfWhenMacOSRefuses() throws {
        let scratch = try UpdaterTests.Scratch(), service = FakeService(), first = item(service, in: scratch.url)
        service.refuses = true
        service.status = .notFound
        try first.set(true)
        #expect(first.isOn && !first.waitsForPlayer)
        #expect(try command(first) == ["/usr/bin/open", "-g", "/Applications/A.app", "--args", "--login"])
        // The player has moved the app.
        let moved = item(service, app: "/Users/a/Applications/A.app", in: scratch.url)
        moved.refresh()
        #expect(try command(moved)[2] == "/Users/a/Applications/A.app")
        // macOS takes it by now, and it must not open twice.
        service.refuses = false
        moved.refresh()
        #expect(service.status == .enabled && !FileManager.default.fileExists(atPath: moved.agent.path))
        try moved.set(false)
        #expect(!moved.isOn)
        moved.refresh()  // off stays off
        #expect(!moved.isOn)
    }
}
