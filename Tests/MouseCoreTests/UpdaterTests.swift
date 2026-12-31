import CryptoKit
import Foundation
import Testing
@testable import MouseCore

struct UpdaterTests {
    private static let identifier = "app.ironveil.mouse.test"

    /// A folder that is removed when the test ends.
    final class Scratch: Sendable {
        let url = FileManager.default.temporaryDirectory.appending(path: "ironveil-mouse-tests-\(UUID().uuidString)", directoryHint: .isDirectory)
        init() throws { try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true) }
        deinit { try? FileManager.default.removeItem(at: url) }
    }

    private func run(_ program: String, _ arguments: [String]) throws {
        let process = Process()
        (process.executableURL, process.arguments, process.standardError) = (URL(filePath: program), arguments, FileHandle.nullDevice)
        try process.run()
        process.waitUntilExit()
        try #require(process.terminationStatus == 0)
    }

    /// A small signed app. Its program is a script, and nothing starts it.
    @discardableResult
    private func makeApp(_ folder: URL, version: String, identifier: String = identifier, system: String = "15.0", signer: String = "-") throws -> URL {
        let app = folder.appending(path: "Ironveil Mouse.app", directoryHint: .isDirectory), manager = FileManager.default
        for part in ["Contents/MacOS", "Contents/Resources"] { try manager.createDirectory(at: app.appending(path: part), withIntermediateDirectories: true) }
        let info: [String: Any] = [
            "CFBundleIdentifier": identifier, "CFBundleExecutable": "run", "CFBundlePackageType": "APPL", "CFBundleShortVersionString": version,
            "LSMinimumSystemVersion": system,
        ]
        try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0).write(to: app.appending(path: "Contents/Info.plist"))
        try Data("from \(version)".utf8).write(to: app.appending(path: "Contents/Resources/note.txt"))
        let program = app.appending(path: "Contents/MacOS/run")
        try Data("#!/bin/sh\n".utf8).write(to: program)
        try manager.setAttributes([.posixPermissions: 0o755], ofItemAtPath: program.path)
        try run("/usr/bin/codesign", ["--force", "--sign", signer, app.path])
        return app
    }

    private func answer(tag: String = "v0.2", hash: String?, name: String = "Ironveil-Mouse.zip", url: String = "https://example.com/a.zip") -> Data {
        Data("""
            {"tag_name": "\(tag)", "body": " Faster.\\r\\n", "assets": [{"name": "\(name)", "browser_download_url": "\(url)",
            "digest": \(hash.map { "\"sha256:\($0)\"" } ?? "null")}]}
            """.utf8)
    }

    /// Version 0.1 in a folder, and the release that `new` makes.
    private func setUp(_ scratch: Scratch, hash: String? = nil, signer: String = "-", new: (URL) throws -> Void) throws -> (Updater, Release) {
        let app = try makeApp(scratch.url.appending(path: "Applications"), version: "0.1", signer: signer), folder = scratch.url.appending(path: "new")
        try new(folder)
        let zip = scratch.url.appending(path: "server.zip")
        try run("/usr/bin/ditto", ["-c", "-k", "--keepParent", folder.path + "/Ironveil Mouse.app", zip.path])
        let real = SHA256.hash(data: try Data(contentsOf: zip)).map { String(format: "%02x", $0) }.joined()
        let release = try #require(try Release(answer: answer(hash: hash ?? real)))
        return (Updater(app: app, identifier: Self.identifier, current: try #require(AppVersion("0.1")), signer: Signer(of: app)) { _ in
            let copy = scratch.url.appending(path: "download.zip")
            try FileManager.default.copyItem(at: zip, to: copy)
            return copy
        }, release)
    }

    private func note(_ updater: Updater) throws -> String { try String(contentsOf: updater.app.appending(path: "Contents/Resources/note.txt"), encoding: .utf8) }

    @Test func readsAReleaseFromGitHub() throws {
        let release = try #require(try Release(answer: answer(hash: "abc")))
        #expect(release.version == AppVersion("0.2") && release.notes == "Faster." && release.sha256 == "abc")
        #expect(try #require(AppVersion("0.10")) > #require(AppVersion("0.9")))
        // Without a checksum, the right file, a safe address or a real version, there is nothing to offer.
        #expect(try Release(answer: answer(hash: nil)) == nil)
        #expect(try Release(answer: answer(hash: "abc", name: "Ironveil.zip")) == nil)
        #expect(try Release(answer: answer(hash: "abc", url: "http://example.com/a.zip")) == nil)
        #expect(try Release(answer: answer(tag: "nightly", hash: "abc")) == nil)
    }

    @Test func putsTheNewAppInPlaceOfTheOldOne() async throws {
        let scratch = try Scratch()
        let (updater, release) = try setUp(scratch) { try makeApp($0, version: "0.2") }
        #expect(!updater.keepsPermission)  // these apps have no certificate
        try await updater.install(release)
        #expect(try note(updater) == "from 0.2")
        #expect(try FileManager.default.contentsOfDirectory(atPath: updater.app.deletingLastPathComponent().path) == ["Ironveil Mouse.app"])
        #expect(!FileManager.default.fileExists(atPath: scratch.url.appending(path: "download.zip").path))
    }

    @Test func keepsTheOldAppWhenTheNewOneIsNotRight() async throws {
        func refuses(_ error: UpdateError, hash: String? = nil, _ new: (URL) throws -> Void) async throws {
            let scratch = try Scratch()
            let (updater, release) = try setUp(scratch, hash: hash, new: new)
            await #expect(throws: error) { try await updater.install(release) }
            #expect(try note(updater) == "from 0.1")
        }
        try await refuses(.damaged, hash: String(repeating: "0", count: 64)) { try makeApp($0, version: "0.2") }
        try await refuses(.damaged) { try makeApp($0, version: "0.2", identifier: "com.example.other") }
        try await refuses(.damaged) { try makeApp($0, version: "0.3") }
        try await refuses(.damaged) {  // changed after it was signed
            try Data("changed".utf8).write(to: makeApp($0, version: "0.2").appending(path: "Contents/Resources/note.txt"))
        }
        try await refuses(.needsMacOS("99.0")) { try makeApp($0, version: "0.2", system: "99.0") }
    }

    /// Apple's own programs have certificates, so they can stand for two signers here.
    @Test func recognisesASigner() throws {
        let calculator = URL(filePath: "/System/Applications/Calculator.app"), chess = URL(filePath: "/System/Applications/Chess.app")
        let signer = try #require(Signer(of: calculator)), scratch = try Scratch()
        #expect(signer.signed(calculator) && !signer.signed(chess))
        #expect(try !signer.signed(makeApp(scratch.url, version: "0.2")) && Signer(of: makeApp(scratch.url.appending(path: "b"), version: "0.2")) == nil)
    }

    /// Only on the Mac that has the certificate of the releases: SIGNED_TESTS=1 swift test
    @Test(.enabled(if: ProcessInfo.processInfo.environment["SIGNED_TESTS"] != nil)) func takesUpdatesOnlyFromTheSameSigner() async throws {
        let certificate = "Ironveil Signing", ours = try Scratch(), foreign = try Scratch()
        let (updater, release) = try setUp(ours, signer: certificate) { try makeApp($0, version: "0.2", signer: certificate) }
        #expect(updater.keepsPermission)
        try await updater.install(release)
        #expect(try note(updater) == "from 0.2")
        let (other, fake) = try setUp(foreign, signer: certificate) { try makeApp($0, version: "0.2") }
        await #expect(throws: UpdateError.notOurs) { try await other.install(fake) }
        #expect(try note(other) == "from 0.1")
    }
}
