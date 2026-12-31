import Foundation

/// Tells games from other programs, because a notch of the wheel is one item in a game, and three lines of a text elsewhere.
public enum GameFinder {
    /// The Mac games in the library of Ironveil. The player has added them there, so they are games, whatever they say themselves.
    public static let ironveil = URL.applicationSupportDirectory.appending(path: "Ironveil/library.mac.json")

    /// What is known about a program. `info` is its Info.plist.
    public static func isGame(program: URL?, info: [String: Any] = [:], library: URL = ironveil) -> Bool {
        if let program, isIn(library, program) { return true }
        if let kind = info["LSApplicationCategoryType"] as? String, kind.contains("games") { return true }
        // Apple's own word for games, which turns on the Game Mode of macOS.
        if ["LSSupportsGameMode", "GCSupportsGameMode"].contains(where: { info[$0] as? Bool == true }) { return true }
        guard let path = program?.path.lowercased() else { return false }
        // A program with a window that is no app was nearly always started by a launcher, as games in Java or Wine are.
        if !path.contains(".app/") { return true }
        // The folders of Steam and of Ironveil. Their games often say nothing about themselves.
        return ["/steamapps/common/", "/ironveil/names/", "/ironveil/games/"].contains { path.contains($0) }
    }

    /// Whether Ironveil itself takes care of the trackpad in this game. It has its own settings for its Windows games.
    public static func isWindowsGameOfIronveil(_ program: URL?) -> Bool { program?.path.lowercased().contains("/ironveil/names/") ?? false }

    /// Read again each time, because it is small and may change at any moment.
    private static func isIn(_ library: URL, _ program: URL) -> Bool {
        struct File: Decodable {
            struct Game: Decodable { let executable: URL }
            let games: [Game]
        }
        guard let data = try? Data(contentsOf: library), let file = try? JSONDecoder().decode(File.self, from: data) else { return false }
        let path = program.resolvingSymlinksInPath().path
        return file.games.contains { path.hasPrefix($0.executable.resolvingSymlinksInPath().path + "/") }
    }
}
