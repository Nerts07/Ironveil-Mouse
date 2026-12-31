import CryptoKit
import Foundation
import Security

/// A version such as 0.2. Compared number by number, so 0.10 is newer than 0.9, and 0.2.0 is the same as 0.2.
public struct AppVersion: Comparable, CustomStringConvertible, Sendable {
    public let description: String
    private let numbers: [Int]

    /// Takes numbers with dots, also with the `v` of a tag on GitHub. Nil for everything else.
    public init?(_ text: String) {
        guard let match = text.wholeMatch(of: /v?([0-9]+(?:\.[0-9]+)*)/) else { return nil }
        let parts = match.1.split(separator: ".")
        var numbers = parts.compactMap { Int($0) }
        guard numbers.count == parts.count else { return nil }  // too large for a number
        while numbers.last == 0 { numbers.removeLast() }
        description = String(match.1)
        self.numbers = numbers
    }

    public static func == (a: AppVersion, b: AppVersion) -> Bool { a.numbers == b.numbers }
    public static func < (a: AppVersion, b: AppVersion) -> Bool { a.numbers.lexicographicallyPrecedes(b.numbers) }
}

/// A version on GitHub. scripts/release.sh makes them.
public struct Release: Equatable, Sendable {
    public static let page = URL(string: "https://github.com/Nerts07/Ironveil-Mouse/releases/latest")!
    static let feed = URL(string: "https://api.github.com/repos/Nerts07/Ironveil-Mouse/releases/latest")!
    static let file = "Ironveil-Mouse.zip"

    public let version: AppVersion
    public let notes: String
    let archive: URL
    let sha256: String

    private struct Answer: Decodable {
        struct Asset: Decodable {
            let name: String
            let browserDownloadUrl: URL
            /// GitHub's own checksum of the file, "sha256:…".
            let digest: String?
        }
        let tagName: String
        let body: String?
        let assets: [Asset]
    }

    /// Reads GitHub's answer. Nil for a release without a file that can be checked, or with another kind of tag.
    init?(answer: Data) throws {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let answer = try decoder.decode(Answer.self, from: answer)
        guard let version = AppVersion(answer.tagName),
              let asset = answer.assets.first(where: { $0.name == Self.file }), asset.browserDownloadUrl.scheme == "https",
              let digest = asset.digest, digest.hasPrefix("sha256:")
        else { return nil }
        self.version = version
        notes = (answer.body ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        archive = asset.browserDownloadUrl
        sha256 = String(digest.dropFirst("sha256:".count))
    }
}

public enum UpdateError: LocalizedError, Equatable {
    case damaged, notOurs, blocked, needsMacOS(String)

    public var errorDescription: String? {
        switch self {
        case .damaged: "The download was damaged. Nothing was changed."
        case .notOurs: "The new version is signed by somebody else, so it was not installed."
        case .blocked: "Move Ironveil Mouse into the Applications folder first, then it can update itself."
        case .needsMacOS(let version): "The new version needs macOS \(version)."
        }
    }
}

/// Replaces this app with a newer one from GitHub.
public struct Updater: Sendable {
    typealias Downloader = @Sendable (_ url: URL) async throws -> URL

    let app: URL
    let identifier: String
    let current: AppVersion
    /// What the next version has to fulfil, as macOS wrote it into the signature of this one. Nil without a certificate.
    let signer: Signer?
    let download: Downloader

    init(app: URL, identifier: String, current: AppVersion, signer: Signer?, download: @escaping Downloader) {
        (self.app, self.identifier, self.current, self.signer, self.download) = (app, identifier, current, signer, download)
    }

    /// Nil when this program is no app, such as with `swift run`.
    public init?(bundle: Bundle = .main) {
        guard bundle.bundleURL.pathExtension == "app", let identifier = bundle.bundleIdentifier,
              let current = (bundle.infoDictionary?["CFBundleShortVersionString"] as? String).flatMap(AppVersion.init)
        else { return nil }
        self.init(app: bundle.bundleURL, identifier: identifier, current: current, signer: Signer(of: bundle.bundleURL)) { url in
            let (file, response) = try await URLSession.shared.download(from: url)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
            return file
        }
    }

    /// Whether macOS keeps the permission "Accessibility" when the next version comes. It does when both have the same signer.
    /// Without a certificate, each version is a stranger to macOS, so the player has to know before anything changes.
    public var keepsPermission: Bool { signer != nil }

    /// Asks GitHub for the latest version. Nil when this one is as new.
    public func newest() async throws -> Release? {
        var request = URLRequest(url: Release.feed, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        let (answer, response) = try await URLSession.shared.data(for: request)
        switch (response as? HTTPURLResponse)?.statusCode {
        case 200: return try Release(answer: answer).flatMap { $0.version > current ? $0 : nil }
        case 404: return nil  // nothing was released yet
        default: throw URLError(.badServerResponse)
        }
    }

    /// Downloads the new app, checks it, and puts it in the place of this one. The old one runs on until `restart`.
    public func install(_ release: Release) async throws {
        let manager = FileManager.default
        // An app from the internet that was never moved runs from a hidden copy, which cannot be changed.
        guard !app.path.contains("/AppTranslocation/"), manager.isWritableFile(atPath: app.deletingLastPathComponent().path) else { throw UpdateError.blocked }
        let archive = try await download(release.archive)
        defer { try? manager.removeItem(at: archive) }
        let hash = SHA256.hash(data: try Data(contentsOf: archive)).map { String(format: "%02x", $0) }.joined()
        guard hash == release.sha256 else { throw UpdateError.damaged }

        // On the same disk as the app, so that both change places in one step and there is never half an app.
        let staging = try manager.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: app, create: true)
        defer { try? manager.removeItem(at: staging) }
        guard try await run("/usr/bin/ditto", ["-x", "-k", archive.path, staging.path]) else { throw UpdateError.damaged }
        let new = staging.appending(path: "Ironveil Mouse.app", directoryHint: .isDirectory)
        try await check(new, is: release.version)
        guard (try? manager.replaceItemAt(app, withItemAt: new, options: .usingNewMetadataOnly)) != nil else { throw UpdateError.blocked }
    }

    /// Whether this is our app, whole, in the promised version, from the same signer, and made for this macOS.
    private func check(_ new: URL, is version: AppVersion) async throws {
        let info = NSDictionary(contentsOf: new.appending(path: "Contents/Info.plist"))
        guard info?["CFBundleIdentifier"] as? String == identifier,
              (info?["CFBundleShortVersionString"] as? String).flatMap(AppVersion.init) == version,
              try await run("/usr/bin/codesign", ["--verify", "--deep", "--strict", new.path])
        else { throw UpdateError.damaged }
        if let signer, !signer.signed(new) { throw UpdateError.notOurs }
        let system = ProcessInfo.processInfo.operatingSystemVersion
        if let needed = (info?["LSMinimumSystemVersion"] as? String).flatMap(AppVersion.init),
           let own = AppVersion("\(system.majorVersion).\(system.minorVersion).\(system.patchVersion)"), needed > own {
            throw UpdateError.needsMacOS(needed.description)
        }
    }

    private func run(_ program: String, _ arguments: [String]) async throws -> Bool {
        let process = Process()
        process.executableURL = URL(filePath: program)
        process.arguments = arguments
        (process.standardInput, process.standardOutput, process.standardError) = (FileHandle.nullDevice, FileHandle.nullDevice, FileHandle.nullDevice)
        return try await withCheckedThrowingContinuation { continuation in
            process.terminationHandler = { continuation.resume(returning: $0.terminationStatus == 0) }
            do { try process.run() } catch {
                process.terminationHandler = nil
                continuation.resume(throwing: error)
            }
        }
    }

    /// Opens the app again as soon as this program has ended. Quit right after this.
    public func restart() throws {
        let waiter = Process()
        waiter.executableURL = URL(filePath: "/bin/sh")
        // It tries again, because macOS may still count the old program as open for a moment. It gives up after about a minute.
        waiter.arguments = ["-c", #"for i in $(seq 600); do kill -0 "$1" 2>/dev/null || { /usr/bin/open "$2" && exit; }; sleep 0.1; done"#, "sh", "\(getpid())", app.path]
        (waiter.standardInput, waiter.standardOutput, waiter.standardError) = (FileHandle.nullDevice, FileHandle.nullDevice, FileHandle.nullDevice)
        try waiter.run()
    }
}

/// Whoever signed an app, by the rule that macOS itself uses to recognise its next version.
public struct Signer: @unchecked Sendable {  // SecRequirement never changes
    private let rule: SecRequirement

    /// Nil for an app without a certificate. Its rule names this one build, so no other version could ever fulfil it.
    public init?(of app: URL) {
        var code: SecStaticCode?, info: CFDictionary?, rule: SecRequirement?
        guard SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess, let code,
              SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation), &info) == errSecSuccess,
              let certificates = (info as? [String: Any])?[kSecCodeInfoCertificates as String] as? [Any], !certificates.isEmpty,
              SecCodeCopyDesignatedRequirement(code, [], &rule) == errSecSuccess, let rule
        else { return nil }
        self.rule = rule
    }

    public func signed(_ app: URL) -> Bool {
        var code: SecStaticCode?
        guard SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess, let code else { return false }
        return SecStaticCodeCheckValidity(code, SecCSFlags(rawValue: kSecCSStrictValidate), rule) == errSecSuccess
    }
}
